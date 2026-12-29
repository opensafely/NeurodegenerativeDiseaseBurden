from ehrql import create_dataset, get_parameter, minimum_of, maximum_of, case, when, years, days
from ehrql.tables.tpp import (
    patients,
    ons_deaths,
    practice_registrations,
)
from codelists import *
from variable_helper_functions import (
    first_matching_tpp_between,
    first_matching_apc_between,
    first_matching_death_between,
    prevalent_tpp,
    prevalent_apc,
    age_on
)

# Create dataset
dataset = create_dataset()

# Configure dummy data
dataset.configure_dummy_data(population_size=2000)

# Get parameter
start_age = get_parameter(name="start_age", type = int)
start_date = get_parameter(name="start_date")
end_date = get_parameter(name="end_date")

# Derive index date, entry age, end date
dob = patients.date_of_birth - days(patients.date_of_birth.day - 15)
index_date = maximum_of(dob + years(start_age), start_date)
death_date = minimum_of(patients.date_of_death, ons_deaths.date)
pat_end_date = minimum_of(end_date, death_date, practice_registrations.for_patient_on(index_date).end_date) 
entryage = case(
    when(index_date <= start_date).then(age_on(start_date, dob)),
    when((index_date > start_date)
         & (index_date <= pat_end_date)).then(float(start_age))
)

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

olists["dementia"] = {
    "snomed": specified_dementia_snomed+unspecified_dementia_snomed+alzheimers_snomed+vascular_snomed+frontotemporal_snomed+lewybody_snomed, 
    "icd": specified_dementia_icd+unspecified_dementia_icd+alzheimers_icd+vascular_icd+frontotemporal_icd
}

# Define population
cond = (first_matching_tpp_between(olists["dementia"]["snomed"], pat_end_date, death_date).is_not_null()
        ) | (first_matching_apc_between(olists["dementia"]["icd"], pat_end_date, death_date).is_not_null()
) | (first_matching_death_between(olists["dementia"]["icd"], index_date, pat_end_date, death_date).is_not_null())

population = (
    ((death_date >= index_date)|(death_date.is_null()))
    & (practice_registrations.exists_for_patient_on(index_date)) 
    & (entryage <= 110) & (entryage >= start_age)
    & (cond)
    )
dataset.define_population(population)

# Generate inci status and survage for competing dementia subtypes
inci_dementia_source = {}
inci_dementia_min = {}
for name in ["osd", "ud", "ad", "vd", "ftd", "dlb"]:
    incident = {}
    if "snomed" in olists[name]:
        incident["primary"] = first_matching_tpp_between(olists[name]["snomed"], pat_end_date, death_date, start_date=index_date)
    if "icd" in olists[name]:
        incident["secondary"] = first_matching_apc_between(olists[name]["icd"], pat_end_date, death_date, start_date=index_date, only_prim_diagnoses=False)
        incident["death"] = first_matching_death_between(olists[name]["icd"], index_date, pat_end_date, death_date) 
    if len(incident) ==1:
        tmp_incident_date = list(incident.values())[0]
    else:
        tmp_incident_date = minimum_of(*incident.values())
    inci_dementia_min[name] = tmp_incident_date   
    inci_dementia_source[name] = incident
inci_dementia_1 = minimum_of(*inci_dementia_min.values())
inci_status = case(
            when(
                (inci_dementia_1 == inci_dementia_min['ad'])&
                ((inci_dementia_1 != inci_dementia_min['vd'])|
                 (inci_dementia_min['vd'].is_null()))&
                ((inci_dementia_1 != inci_dementia_min['osd'])|
                 (inci_dementia_min['osd'].is_null()))&
                ((inci_dementia_1 != inci_dementia_min['ftd'])|
                 (inci_dementia_min['ftd'].is_null()))&
                ((inci_dementia_1 != inci_dementia_min['dlb'])|
                 (inci_dementia_min['dlb'].is_null()))
                ).then('ad'),
            when(
                (inci_dementia_1 == inci_dementia_min['vd'])&
                ((inci_dementia_1 != inci_dementia_min['ad'])|
                 (inci_dementia_min['ad'].is_null()))&
                ((inci_dementia_1 != inci_dementia_min['osd'])|
                 (inci_dementia_min['osd'].is_null()))&
                ((inci_dementia_1 != inci_dementia_min['ftd'])|
                 (inci_dementia_min['ftd'].is_null()))&
                ((inci_dementia_1 != inci_dementia_min['dlb'])|
                 (inci_dementia_min['dlb'].is_null()))
                ).then('vd'), 
            when(
                (inci_dementia_1 == inci_dementia_min['ud'])&
                ((inci_dementia_1 != inci_dementia_min['vd'])|
                 (inci_dementia_min['vd'].is_null()))&
                ((inci_dementia_1 != inci_dementia_min['osd'])|
                 (inci_dementia_min['osd'].is_null()))&
                ((inci_dementia_1 != inci_dementia_min['ad'])|
                 (inci_dementia_min['ad'].is_null()))&
                ((inci_dementia_1 != inci_dementia_min['ftd'])|
                 (inci_dementia_min['ftd'].is_null()))&
                ((inci_dementia_1 != inci_dementia_min['dlb'])|
                 (inci_dementia_min['dlb'].is_null()))
                ).then('ud'),   
            when(
                (inci_dementia_1 == inci_dementia_min['ftd'])&
                ((inci_dementia_1 != inci_dementia_min['vd'])|
                 (inci_dementia_min['vd'].is_null()))&
                ((inci_dementia_1 != inci_dementia_min['osd'])|
                 (inci_dementia_min['osd'].is_null()))&
                ((inci_dementia_1 != inci_dementia_min['ad'])|
                 (inci_dementia_min['ad'].is_null()))&
                ((inci_dementia_1 != inci_dementia_min['dlb'])|
                 (inci_dementia_min['dlb'].is_null()))
                ).then('ftd'), 
            when(
                (inci_dementia_1 == inci_dementia_min['dlb'])&
                ((inci_dementia_1 != inci_dementia_min['vd'])|
                 (inci_dementia_min['vd'].is_null()))&
                ((inci_dementia_1 != inci_dementia_min['osd'])|
                 (inci_dementia_min['osd'].is_null()))&
                ((inci_dementia_1 != inci_dementia_min['ftd'])|
                 (inci_dementia_min['ftd'].is_null()))&
                ((inci_dementia_1 != inci_dementia_min['ad'])|
                 (inci_dementia_min['ad'].is_null()))
                ).then('dlb'), 
            when(
                (inci_dementia_1 == inci_dementia_min['ad'])&
                (inci_dementia_1 == inci_dementia_min['vd'])&
                ((inci_dementia_1 != inci_dementia_min['osd'])|
                 (inci_dementia_min['osd'].is_null()))&
                ((inci_dementia_1 != inci_dementia_min['ftd'])|
                 (inci_dementia_min['ftd'].is_null()))&
                ((inci_dementia_1 != inci_dementia_min['dlb'])|
                 (inci_dementia_min['dlb'].is_null()))
                ).then('advdmixed'), 
            when(inci_dementia_1.is_not_null()).then('osdmixed'),  
            when((death_date >= index_date) & (death_date <= pat_end_date)).then("death"),
            otherwise = 'censored'     
        )

setattr(dataset,
        f"event_dementia_compete",
        inci_status
    )

setattr(
        dataset,
        f"survage_dementia_compete",
        age_on(minimum_of(pat_end_date, inci_dementia_1), dob)
        )

# Generate prevalent status for all dementia
prev_dementia = []
prev_dementia.append(
                prevalent_tpp(olists["dementia"]["snomed"], index_date, death_date)
            )
prev_dementia.append(
                prevalent_apc(olists["dementia"]["icd"], index_date, death_date)
            )
prevalent_dementia = maximum_of(*prev_dementia)
setattr(
        dataset,
        f"prev_bin_dementia",
        prevalent_dementia
    )

#Add data source for dementia subtypes
for name in ['ad', 'vd', 'ud', 'ftd', 'dlb', 'osd']:
    if name in ['ad', 'vd']:
        setattr(
                dataset,
                f"event_{name}_source_primary",
                case(
                    when((getattr(dataset, "event_dementia_compete").is_in([name, 'advdmixed', 'osdmixed'])) & (inci_dementia_1 == inci_dementia_source[name]["primary"])).then(1),
                    otherwise = 0              
                )
                )
        setattr(
                dataset,
                f"event_{name}_source_secondary",
                case(
                    when((getattr(dataset, "event_dementia_compete").is_in([name, 'advdmixed', 'osdmixed'])) & (inci_dementia_1 == inci_dementia_source[name]["secondary"])).then(1),
                    otherwise = 0              
                )
                )
        setattr(
                dataset,
                f"event_{name}_source_death",
                case(
                    when((getattr(dataset, "event_dementia_compete").is_in([name, 'advdmixed', 'osdmixed'])) & (inci_dementia_1 == inci_dementia_source[name]["death"])).then(1),
                    otherwise = 0              
                )
                )
    elif name == 'dlb':
        setattr(
                dataset,
                f"event_{name}_source_primary",
                case(
                    when((getattr(dataset, "event_dementia_compete").is_in([name, 'osdmixed'])) & (inci_dementia_1 == inci_dementia_source[name]["primary"])).then(1),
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
    elif name == 'ud':
        setattr(
                dataset,
                f"event_{name}_source_primary",
                case(
                    when((getattr(dataset, "event_dementia_compete").is_not_in(['death', 'censored'])) & (inci_dementia_1 == inci_dementia_source[name]["primary"])).then(1),
                    otherwise = 0                
                )
                )
        setattr(
                dataset,
                f"event_{name}_source_secondary",
                case(
                    when((getattr(dataset, "event_dementia_compete").is_not_in(['death', 'censored'])) & (inci_dementia_1 == inci_dementia_source[name]["secondary"])).then(1),
                    otherwise = 0              
                )
                )
        setattr(
                dataset,
                f"event_{name}_source_death",
                case(
                    when((getattr(dataset, "event_dementia_compete").is_not_in(['death', 'censored'])) & (inci_dementia_1 == inci_dementia_source[name]["death"])).then(1),
                    otherwise = 0              
                )
                )
    else:
        setattr(
                dataset,
                f"event_{name}_source_primary",
                case(
                    when((getattr(dataset, "event_dementia_compete").is_in([name, 'osdmixed'])) & (inci_dementia_1 == inci_dementia_source[name]["primary"])).then(1),
                    otherwise = 0              
                )
                )
        setattr(
                dataset,
                f"event_{name}_source_secondary",
                case(
                    when((getattr(dataset, "event_dementia_compete").is_in([name, 'osdmixed'])) & (inci_dementia_1 == inci_dementia_source[name]["secondary"])).then(1),
                    otherwise = 0              
                )
                )
        setattr(
                dataset,
                f"event_{name}_source_death",
                case(
                    when((getattr(dataset, "event_dementia_compete").is_in([name, 'osdmixed'])) & (inci_dementia_1 == inci_dementia_source[name]["death"])).then(1),
                    otherwise = 0              
                )
                )  
