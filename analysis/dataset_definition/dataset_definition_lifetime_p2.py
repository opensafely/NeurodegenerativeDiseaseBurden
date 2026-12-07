from ehrql import create_dataset, get_parameter, minimum_of, maximum_of, case, when, years, days, table_from_file
from ehrql.tables.tpp import (
    patients,
    ons_deaths,
    practice_registrations,
    addresses
)
from codelists import *
from variable_helper_functions import (
    get_cms_on_date,
    get_latest_ethnicity,
    first_matching_tpp_between,
    first_matching_apc_between,
    first_matching_death_between,
    prevalent_tpp,
    prevalent_apc,
)
from datetime import date

# Create dataset
dataset = create_dataset()

# Configure dummy data
dataset.configure_dummy_data(population_size=2000)

# Get parameter
start_age = get_parameter(name="start_age", type = int)
start_date = get_parameter(name="start_date")
end_date = get_parameter(name="end_date")

# Derive index date, entry age, end date
dataset.dob = patients.date_of_birth - days(patients.date_of_birth.day - 15)
index_date = maximum_of(dataset.dob + years(start_age), start_date)
death_date = minimum_of(patients.date_of_death, ons_deaths.date)
pat_end_date = minimum_of(end_date, death_date, practice_registrations.for_patient_on(index_date).end_date) 
dataset.entryage = case(
    when(index_date <= start_date).then((date.fromisoformat(start_date) - dataset.dob).days/365),
    when((index_date > start_date)
         & (index_date <= pat_end_date)).then(float(start_age))
)

## Sex
dataset.cov_cat_sex = patients.sex

## Region
dataset.cov_cat_region = practice_registrations.for_patient_on(index_date).practice_nuts1_region_name

## IMD and MSOA
patient_address = addresses.for_patient_on(index_date)
dataset.cov_cat_imd = patient_address.imd_decile
dataset.cov_cat_msoa = patient_address.msoa_code

## Ethnicity
dataset.cov_cat_ethnicity = get_latest_ethnicity(
    index_date, ethnicity_codelist, grouping=16
)

## Cambridge Multimorbidity Score (CMS)
dataset.cov_num_cms = get_cms_on_date(index_date, death_date, return_components=False)

# Outcomes
olists = {
    "osd": {"snomed": specified_dementia_snomed, "icd": specified_dementia_icd},
    "ud": {"snomed": unspecified_dementia_snomed, "icd": unspecified_dementia_icd},
    "ad": {"snomed": alzheimers_snomed, "icd": alzheimers_icd},
    "cjd": {"snomed": cjd_snomed, "icd": cjd_icd},
    "pd": {"snomed": parkinsons_snomed, "icd": parkinsons_icd},
    "ftd": {"snomed": frontotemporal_snomed, "icd": frontotemporal_icd},
    "mnd": {"snomed": motor_snomed, "icd": motor_icd},
    "psp": {"snomed": palsy_snomed, "icd": palsy_icd},
    "vd": {"snomed": vascular_snomed, "icd": vascular_icd},
    "hd": {"snomed": huntingtons_snomed, "icd": huntingtons_icd},
    "msa": {"snomed": multiatrophy_snomed, "icd": multiatrophy_icd},
    "cbd": {"snomed": corticobasal_snomed},
    "dlb": {"snomed": lewybody_snomed}
}

snomedlist = []
icdlist = []
for name, codes in olists.items():
    if "snomed" in codes:
        snomedlist += codes["snomed"]
    if "icd" in codes:
        icdlist += codes["icd"]  
olists["anyneuro"] = {"snomed": snomedlist,
                      "icd": icdlist}

olists["dementia"] = {
    "snomed": specified_dementia_snomed+unspecified_dementia_snomed+alzheimers_snomed+vascular_snomed+frontotemporal_snomed+lewybody_snomed, 
    "icd": specified_dementia_icd+unspecified_dementia_icd+alzheimers_icd+vascular_icd+frontotemporal_icd
}

# For other neuro disease
for name in ["cjd", "pd", "mnd", "psp", "hd", "msa", "cbd", "anyneuro"]:
    codes = olists[name]  
    incident = {}
    prevalent_start = []

    if "snomed" in codes:
        ## Primary care incidence
        incident["primary"] = first_matching_tpp_between(codes["snomed"], pat_end_date, death_date, start_date=index_date)
        
        ### Identify prevalent cases
        prevalent_start.append(
            prevalent_tpp(codes["snomed"], index_date, death_date)
        )
    
    if "icd" in codes:
        ## Secondary care incidence
        incident["secondary"] = first_matching_apc_between(codes["icd"], pat_end_date, death_date, start_date=index_date, only_prim_diagnoses=False)

        ## Death incidence
        incident["death"] = first_matching_death_between(codes["icd"], index_date, pat_end_date, death_date)
        
        ### Identify prevalent cases
        prevalent_start.append(
            prevalent_apc(codes["icd"], index_date, death_date)
        )

    # Add prevalance status for other neuro disease
    if len(prevalent_start) == 1:
        tmp_prev = prevalent_start[0]
    elif len(prevalent_start) > 1:
        tmp_prev = maximum_of(*prevalent_start)

    setattr(
        dataset,
        f"prev_bin_{name}",
        tmp_prev
    )
    
    # Add incidence status for other neuro disease
    if len(incident) ==1:
        tmp_incident_date = list(incident.values())[0]
    else:
        tmp_incident_date  = minimum_of(*incident.values())
            
    # Event: censored, neuro, death
    setattr(
        dataset,
        f"event_{name}",
        case(
            when(tmp_incident_date.is_not_null()).then("neuro"),
            when((death_date >= index_date) & (death_date <= pat_end_date)).then("death"),
            otherwise="censored",
        )
    )

    # Add data source for other neuro disease
    if name == 'cbd':
        setattr(
                dataset,
                f"event_{name}_source_primary",
                case(
                    when(getattr(dataset, f"event_{name}").is_in(["neuro"])).then(1),
                    otherwise = 0                
                )
                )
        setattr(
                dataset,
                f"event_{name}_source_secondary",
                case(
                    when(True).then(0),                
                )
                )
        setattr(
                dataset,
                f"event_{name}_source_death",
                case(
                    when(True).then(0),           
                )
                )
    else:
        setattr(
                dataset,
                f"event_{name}_source_primary",
                case(
                    when((getattr(dataset, f"event_{name}").is_in(["neuro"])) & (tmp_incident_date == incident["primary"])).then(1),
                    otherwise = 0              
                )
                )
        setattr(
                dataset,
                f"event_{name}_source_secondary",
                case(
                    when((getattr(dataset, f"event_{name}").is_in(["neuro"])) & (tmp_incident_date == incident["secondary"])).then(1),
                    otherwise = 0              
                )
                )
        setattr(
                dataset,
                f"event_{name}_source_death",
                case(
                    when((getattr(dataset, f"event_{name}").is_in(["neuro"])) & (tmp_incident_date == incident["death"])).then(1),
                    otherwise = 0              
                )
                )
        
    # Survage for other neuro disease
    tmp_fu = minimum_of(pat_end_date, tmp_incident_date)
    setattr(
        dataset,
        f"survage_{name}",
        (tmp_fu - dataset.dob).days/365
    )

for name in ["dementia"]:
    codes = olists[name]
    incident = {}
    
    ## Primary care incidence
    incident["primary"] = first_matching_tpp_between(codes["snomed"], pat_end_date, death_date, start_date=index_date)

    ## Secondary care incidence
    incident["secondary"] = first_matching_apc_between(codes["icd"], pat_end_date, death_date, start_date=index_date, only_prim_diagnoses=False)

    ## Death incidence
    incident["death"] = first_matching_death_between(codes["icd"], index_date, pat_end_date, death_date)

    tmp_incident_date  = minimum_of(*incident.values())
            
    # Event: censored, neuro, death
    setattr(
        dataset,
        f"event_{name}",
        case(
            when(tmp_incident_date.is_not_null()).then("neuro"),
            when((death_date >= index_date) & (death_date <= pat_end_date)).then("death"),
            otherwise="censored",
        )
    )

    setattr(
            dataset,
            f"event_{name}_source_primary",
            case(
                when((getattr(dataset, f"event_{name}").is_in(["neuro"])) & (tmp_incident_date == incident["primary"])).then(1),
                otherwise = 0              
            )
            )
    setattr(
            dataset,
            f"event_{name}_source_secondary",
            case(
                when((getattr(dataset, f"event_{name}").is_in(["neuro"])) & (tmp_incident_date == incident["secondary"])).then(1),
                otherwise = 0              
            )
            )
    setattr(
            dataset,
            f"event_{name}_source_death",
            case(
                when((getattr(dataset, f"event_{name}").is_in(["neuro"])) & (tmp_incident_date == incident["death"])).then(1),
                otherwise = 0              
            )
            )
        
    tmp_fu = minimum_of(pat_end_date, tmp_incident_date)
    setattr(
        dataset,
        f"survage_{name}",
        (tmp_fu - dataset.dob).days/365
    )

## Columns from 1st
demdict = {f"event_{n}_source_{s}": int for n in ['ad', 'vd', 'ud', 'ftd', 'dlb', 'osd'] for s in ['primary','secondary','death']}
demcols = table_from_file(
    f"output/dataset_definition/dataset-lifetime-{start_date.replace('-','')}_{end_date.replace('-','')}_age{start_age}_p1.csv.gz",
    columns={
        "event_dementia_compete": str,
        "survage_dementia_compete": float,
        "prev_bin_dementia": int,
        **demdict
    }
)
dataset.event_dementia_compete = demcols.event_dementia_compete
dataset.survage_dementia_compete = demcols.survage_dementia_compete
dataset.prev_bin_dementia = demcols.prev_bin_dementia
for col in demdict.keys():
    setattr(dataset, col, getattr(demcols, col))

# Define population
population = (
    ((death_date >= index_date)|(death_date.is_null()))
    & (practice_registrations.exists_for_patient_on(index_date)) 
    & (dataset.entryage <= 110) & (dataset.entryage >= start_age)
    )
dataset.define_population(population)