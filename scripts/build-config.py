"""Write layers-input.json. The config is long and repetitive (one kind list per
tab, a dozen LANDFIRE layers, two sets of sections), so it is generated here and
the JSON is checked in. Edit this file, run it, and commit both."""
import json
from pathlib import Path

APP = Path(__file__).resolve().parent.parent
GLEN = "https://cdn.jsdelivr.net/gh/SchmidtDSE/glen@135d13b8c4d2a35c90797ac3f38f634c90ad8b7b"
S3 = "https://s3-west.nrp-nautilus.io"
HOST = "https://us-wildfire.nrp-nautilus.io"

FIRE_KINDS = ["region", "fire", "state", "county", "nf", "area"]
AREA_KINDS = ["state", "county", "nf", "area"]          # fires tab, with ground of their own
NOT_FIRE = ["region", "state", "county", "nf", "area"]
PLAN_KINDS = ["forest", "huc12", "plan_area"]

def initcap(col):
    return f"array_to_string(list_transform(string_split(lower(trim({col})), ' '), w -> upper(w[1]) || w[2:]), ' ')"

BBOX = "ST_XMin(geom) AS xmin, ST_YMin(geom) AS ymin, ST_XMax(geom) AS xmax, ST_YMax(geom) AS ymax"
MTBS_PQ = f"read_parquet('{S3}/public-fire/mtbs-perimeters-1984-2024.parquet')"
MTBS_HEX = "read_parquet('s3://public-fire/mtbs-perimeters-1984-2024/hex/h0=*/data_0.parquet')"
FOREST_PQ = f"read_parquet('{S3}/public-usfs/administrative-forest.parquet')"
FOREST_HEX = "read_parquet('s3://public-usfs/administrative-forest/hex/h0=*/data_0.parquet')"
STATE_PQ = f"read_parquet('{S3}/public-census/census-2024/state.parquet')"
STATE_HEX = "read_parquet('s3://public-census/census-2024/state/hex/h0=*/data_0.parquet')"
COUNTY_PQ = f"read_parquet('{S3}/public-census/census-2024/county.parquet')"
COUNTY_HEX = "read_parquet('s3://public-census/census-2024/county/hex/h0=*/data_0.parquet')"
HU12_PQ = f"read_parquet('{S3}/public-usgs-wbd/wbd/hu12.parquet')"
HU12_HEX = "read_parquet('s3://public-usgs-wbd/wbd/hu12/hex/h0=*/data_0.parquet')"

YEAR = ["to-number", ["slice", ["get", "Ig_Date"], 0, 4]]
YEAR_FILTER = ["all", [">=", YEAR, "{{YEARS_MIN}}"], ["<=", YEAR, "{{YEARS_MAX}}"]]
OUTLINE_ONLY = {"line_opacity": 0, "selected": "#ff8a3d", "selected_width": 2.2, "line": "rgba(0,0,0,0)"}

fire_search = (f"SELECT CAST(_cng_fid AS VARCHAR) AS id, {initcap('Incid_Name')} || ' (' || left(Event_ID, 2) || ', ' || year(Ig_Date) || ')' AS name, "
               f"concat_ws(' · ', Incid_Type, printf('%,d acres', BurnBndAc)) AS label, {BBOX} FROM {MTBS_PQ}")
forest_list = f"SELECT ADMINFORES AS id, FORESTNAME AS name, {BBOX} FROM {FOREST_PQ} ORDER BY FORESTNAME"
forest_boundary = {"url": f"{S3}/public-usfs/administrative-forest.pmtiles", "source_layer": "administrative-forest",
                   "id_prop": "ADMINFORES", "name_prop": "FORESTNAME"}
county_search = (f"SELECT c.GEOID AS id, c.NAMELSAD || ', ' || s.STUSPS AS name, {BBOX.replace('geom', 'c.geom')} "
                 f"FROM {COUNTY_PQ} c JOIN (SELECT STATEFP, STUSPS FROM {STATE_PQ}) s USING (STATEFP)")
hu12_search = f"SELECT huc12 AS id, name, concat_ws(' · ', huc12, states, printf('%,.0f acres', areaacres)) AS label, {BBOX.replace('geom', 'shape')} FROM {HU12_PQ}"  # WBD's geometry column is shape

subject = {
    "label": "Subject",
    "tabs": [
        {"id": "fires", "label": "Fires", "kinds": FIRE_KINDS[1:], "region": True},
        {"id": "plan", "label": "Plan", "kinds": PLAN_KINDS},
    ],
    "region": {
        "id": "US", "label": "United States", "kind_label": "All fires",
        # a click on a fire perimeter over the national view opens that fire's report (glen#647)
        "pick": {"map": "fire"},
        # Read only by sections that the region does not show (fuels, hazard); the
        # FIRES token reads no subject cells for the region.
        "cells": f"SELECT DISTINCT h0, h8, NULL::UBIGINT AS h10 FROM {STATE_HEX}",
    },
    "kinds": [
        {"id": "fire", "label": "One fire", "singular": "Fire", "plural": "Fires", "pick": ["search", "map"],
         "search": fire_search + " WHERE Incid_Name ILIKE '%{{QUERY}}%' ORDER BY BurnBndAc DESC LIMIT 12",
         "lookup": fire_search + " WHERE _cng_fid = TRY_CAST('{{ID}}' AS BIGINT)",
         "cells": f"SELECT DISTINCT h0, h8, h10 FROM {MTBS_HEX} WHERE _cng_fid = TRY_CAST('{{{{ID}}}}' AS BIGINT)",
         "boundary": {"url": f"{S3}/public-fire/mtbs-perimeters-1984-2024.pmtiles",
                      "source_layer": "mtbs-perimeters-1984-2024", "id_prop": "_cng_fid", "name_prop": "Incid_Name",
                      "filter": YEAR_FILTER, "style": OUTLINE_ONLY},
         "hint": "Type a fire's name to find it among the 30,730 MTBS perimeters (1984–2024), or click a perimeter on the map. A fire's report ignores the year window and the fire types."},
        {"id": "state", "label": "States", "singular": "State", "plural": "States", "pick": ["list", "map"],
         "list": f"SELECT GEOID AS id, NAME AS name, {BBOX} FROM {STATE_PQ} ORDER BY NAME",
         "cells": f"SELECT DISTINCT h0, h8, NULL::UBIGINT AS h10 FROM {STATE_HEX} WHERE GEOID = '{{{{ID}}}}'",
         "boundary": {"url": f"{S3}/public-census/census-2024/state.pmtiles", "source_layer": "state",
                      "id_prop": "GEOID", "name_prop": "NAME"}},
        {"id": "county", "label": "Counties", "singular": "County", "plural": "Counties", "pick": ["search", "map"],
         "search": county_search + " WHERE c.NAMELSAD ILIKE '%{{QUERY}}%' ORDER BY length(c.NAMELSAD), name LIMIT 12",
         "lookup": county_search + " WHERE c.GEOID = '{{ID}}'",
         "cells": f"SELECT DISTINCT h0, h8, NULL::UBIGINT AS h10 FROM {COUNTY_HEX} WHERE GEOID = '{{{{ID}}}}'",
         "boundary": {"url": f"{S3}/public-census/census-2024/county.pmtiles", "source_layer": "county",
                      "id_prop": "GEOID", "name_prop": "NAMELSAD"},
         "hint": "Type a county's name, or click one on the map."},
        {"id": "nf", "label": "National forests", "singular": "National forest", "plural": "National forests, for the Fires report",
         "pick": ["list", "map"], "list": forest_list,
         "cells": f"SELECT DISTINCT h0, h8, h10 FROM {FOREST_HEX} WHERE ADMINFORES = '{{{{ID}}}}'",
         "boundary": forest_boundary,
         "hint": "A national forest's administrative boundary, which includes private and state inholdings."},
        {"id": "area", "label": "Your area", "singular": "Area", "plural": "Your area, for the Fires report", "pick": ["draw", "upload"]},
        {"id": "forest", "label": "National forests", "singular": "National forest", "plural": "National forests, for a treatment plan",
         "pick": ["list", "map"], "list": forest_list,
         "cells": f"SELECT DISTINCT h0, h8, NULL::UBIGINT AS h10 FROM {FOREST_HEX} WHERE ADMINFORES = '{{{{ID}}}}'",
         "boundary": forest_boundary,
         "hint": "Plan within a national forest's administrative boundary. By default only its GAP 3 (multiple-use) land is planned, which leaves out private inholdings."},
        {"id": "huc12", "label": "Subwatersheds", "singular": "Subwatershed", "plural": "HUC12 subwatersheds, for a treatment plan",
         "pick": ["search", "map"],
         "search": hu12_search + " WHERE name ILIKE '%{{QUERY}}%' ORDER BY length(name), name LIMIT 12",
         "lookup": hu12_search + " WHERE huc12 = '{{ID}}'",
         "cells": f"SELECT DISTINCT h0, h8, NULL::UBIGINT AS h10 FROM {HU12_HEX} WHERE huc12 = '{{{{ID}}}}'",
         "boundary": {"url": f"{S3}/public-usgs-wbd/wbd/hu12.pmtiles", "source_layer": "hu12",
                      "id_prop": "huc12", "name_prop": "name"},
         "hint": "Type a HUC12 subwatershed's name (about 30,000 acres each), or click one on the map."},
        {"id": "plan_area", "label": "Your area", "singular": "Area", "plural": "Your area, for a treatment plan", "pick": ["draw", "upload"],
         "hint": "Draw or upload a planning area. A drawn area is not treatable land as drawn: the Planning area section reports how much of it is multiple-use public land, protected land and private land."},
    ],
}

weight_opts = [round(x * 0.05, 2) for x in range(21)]
controls = [
    {"id": "years", "label": "Fire years", "token": "YEARS", "control": "range",
     "options": list(range(1984, 2025)), "default": [2018, 2022], "all_label": "1984–2024",
     "when": {"kind": NOT_FIRE}},
    {"id": "fire_types", "label": "Fire types", "token": "FIRE_TYPE", "when": {"kind": NOT_FIRE},
     "options": [
         {"value": "wildfire", "label": "Wildfires", "tokens": {"FIRE_TYPES": "'Wildfire', 'Wildland Fire Use', 'Unknown'"}},
         {"value": "rx", "label": "Prescribed", "tokens": {"FIRE_TYPES": "'Prescribed Fire'"}},
         {"value": "all", "label": "All", "tokens": {"FIRE_TYPES": "'Wildfire', 'Wildland Fire Use', 'Unknown', 'Prescribed Fire'"}}],
     "default": "wildfire"},
    {"id": "w_wui", "label": "Weight: communities nearby", "token": "W_WUI", "control": "slider",
     "options": weight_opts, "default": 0.4, "when": {"kind": PLAN_KINDS}},
    {"id": "w_hazard", "label": "Weight: wildfire hazard", "token": "W_HAZARD", "control": "slider",
     "options": weight_opts, "default": 0.35, "when": {"kind": PLAN_KINDS}},
    {"id": "w_carbon", "label": "Weight: irrecoverable carbon", "token": "W_CARBON", "control": "slider",
     "options": weight_opts, "default": 0.25, "when": {"kind": PLAN_KINDS}},
    {"id": "k", "label": "Project size", "token": "K", "control": "segmented",
     "options": [{"value": 1, "label": "7 units (~1,270 ac)"}, {"value": 2, "label": "19 units (~3,460 ac)"},
                 {"value": 3, "label": "37 units (~6,740 ac)"}],
     "default": 2, "when": {"kind": PLAN_KINDS}},
    {"id": "n_projects", "label": "Project areas", "token": "N_PROJECTS", "control": "slider",
     "options": [1, 2, 3, 4, 5, 6, 8, 10, 12, 15, 20], "default": 8, "when": {"kind": PLAN_KINDS}},
    {"id": "canopy", "label": "Minimum canopy cover", "token": "CANOPY", "control": "slider",
     "options": [0, 10, 20, 30, 40, 50], "format": "{}%", "default": 20, "when": {"kind": PLAN_KINDS}},
    {"id": "burn_since", "label": "Leave out ground burned since", "token": "BURN_SINCE", "control": "select",
     "options": [{"value": 2020, "label": "2020"}, {"value": 2015, "label": "2015"}, {"value": 2010, "label": "2010"},
                 {"value": 9999, "label": "Leave none out"}],
     "default": 2015, "when": {"kind": PLAN_KINDS}},
    {"id": "land", "label": "Land to plan", "token": "LAND", "control": "segmented",
     "options": [{"value": "gap3", "label": "Multiple-use public (GAP 3)"}, {"value": "all", "label": "All land"}],
     "default": "gap3", "when": {"kind": PLAN_KINDS}},
    {"id": "gap2", "label": "GAP 2 land", "token": "GAP2", "control": "segmented",
     "options": [{"value": "exclude", "label": "Leave out"}, {"value": "include", "label": "Include"}],
     "default": "exclude", "when": {"kind": PLAN_KINDS}},
]

def q(path):
    return {"file": f"sql/{path}.sql"}

def when(kinds):
    return {"kind": kinds}

sections = [
    {"id": "fires", "label": "Fires", "color": "#b4441c", "in_menu": False, "when": when(FIRE_KINDS),
     "blurb": "The fires counted here: every MTBS fire of the chosen types in the year window whose perimeter falls in the subject, or one fire.",
     "method": "Perimeters are Monitoring Trends in Burn Severity (MTBS) burned-area boundaries, 1984–2024, indexed to H3 resolution-10 cells (about 3.7 acres). MTBS maps only large fires: 1,000 acres or more in the West and 500 acres or more in the East, so a count here is not every fire, though large fires are most of the area burned. MTBS's 2023 and 2024 mapping is incomplete (the 2024 Park Fire in California is missing), so the default window ends in 2022. Burned acres count each cell once, however many fires burned it; reburned acres are cells inside two or more perimeters in the window. MTBS records no cause, so cause is from FPA-FOD (1992–2024): for one fire, its own record, linked by MTBS event id; otherwise every ignition point on the burned ground in the same years, small fires included.",
     "queries": {"summary": q("fires/summary"), "by_year": q("fires/by_year"), "by_type": q("fires/by_type"),
                 "by_state": q("fires/by_state"), "largest": q("fires/largest"), "detail": q("fires/detail"),
                 "cause": q("fires/cause")},
     "cards": [
         {"type": "text", "query": "detail", "when": when(["fire"]),
          "html": "<p><b>{fire}</b> ({type}) burned <b>{acres} acres</b> by MTBS's burned-area boundary. Ignited {ignited}. MTBS assessment: {assessment}. Event {event_id}.</p>"},
         {"type": "number", "query": "summary", "field": "n_fires", "label": "Fires", "format": "int", "when": when(NOT_FIRE)},
         {"type": "number", "query": "summary", "field": "burned_acres", "label": "Burned", "format": "acres", "area_template": "in {}"},
         {"type": "number", "query": "summary", "field": "frac_reburned", "label": "Burned more than once", "format": "pct",
          "detail_field": "reburned_acres", "detail_format": "acres", "when": when(NOT_FIRE)},
         {"type": "bar", "query": "by_year", "title": "Acres burned by year", "category": "year", "sort": False,
          "series": [{"field": "acres", "label": "Acres", "color": "#b4441c"}], "format": "acres", "when": when(NOT_FIRE)},
         {"type": "bar", "query": "by_state", "title": "Acres burned by state", "category": "state", "limit": 15,
          "series": [{"field": "acres", "label": "Acres", "color": "#d1602d"}], "format": "acres", "when": when(["region"])},
         {"type": "bar", "query": "by_type", "title": "Acres burned by MTBS incident type", "category": "type",
          "series": [{"field": "acres", "label": "Acres", "color": "#8d6e63"}], "format": "acres", "when": when(NOT_FIRE)},
         {"type": "bar", "query": "cause", "title": "Cause of the reported ignitions (FPA-FOD)", "category": "cause",
          "series": [{"field": "n_ignitions", "label": "Ignitions", "color": "#6d4c41"}], "format": "int"},
         {"type": "table", "query": "largest", "title": "Largest fires", "when": when(NOT_FIRE),
          "columns": [{"field": "fire", "label": "Fire"}, {"field": "year", "label": "Year"}, {"field": "type", "label": "Type"},
                      {"field": "acres_inside", "label": "Acres here", "format": "acres"},
                      {"field": "fire_acres", "label": "Fire's acres", "format": "acres"}]},
     ]},
    {"id": "severity", "label": "Burn severity", "color": "#7f1d1d", "when": when(FIRE_KINDS),
     "blurb": "How severely the ground burned, from MTBS, in the year each fire burned it.",
     "method": "MTBS thematic burn severity (1984–2024, conterminous United States and Alaska), as the share of each resolution-10 cell in each class, joined to each burned cell in the year of its fire. Not every MTBS perimeter has a severity mosaic, and Hawaii and Puerto Rico have none; 'Mapped by MTBS' gives the share of the burned ground with a severity class. Shares by class are of the mapped ground in classes 1–4.",
     "queries": {"severity": q("severity/severity")},
     "cards": [
         {"type": "number", "query": "severity", "field": "frac_high", "label": "High severity", "format": "pct",
          "detail_field": "high_acres", "detail_format": "acres", "detail_template": "{} of mapped ground"},
         {"type": "number", "query": "severity", "field": "frac_mapped", "label": "Mapped by MTBS", "format": "pct"},
         {"type": "bar", "query": "severity", "title": "Burned ground by severity class", "category": "class", "sort": False,
          "series": [{"field": "acres", "label": "Acres", "color": "#7f1d1d"}], "format": "acres"},
     ]},
    {"id": "landfire", "label": "Vegetation and fuels", "color": "#8d6e63", "when": when(FIRE_KINDS),
     "blurb": "What LANDFIRE maps on the burned ground today, how far it has departed from its historical fire regime, and the fuels on ground that has not burned since 1984.",
     "method": "LANDFIRE 2024 (version 2.5.0), 30 m, conterminous United States (burned ground in Alaska is not counted), as the dominant class in each H3 resolution-10 cell; each burned cell counts once. LANDFIRE updates its maps for recent disturbance, so for older fires these maps show what the burned ground has become, not what burned. Vegetation is Existing Vegetation Type rolled up to its physiognomy; exotic herbaceous types are mostly invasive annual grasses, which can shorten the interval between fires. Vegetation Condition Class measures departure from the historical reference condition (I.A 0–16% to III.B 84–100%); water, developed, barren and agricultural land is not rated. Fuels are the 40 Scott and Burgan fire behavior fuel models grouped by the fuel that carries fire, on the subject's ground inside no MTBS perimeter since 1984; small fires MTBS does not map are not taken out.",
     "queries": {"evt": q("landfire/evt"), "evt_summary": q("landfire/evt_summary"), "vcc": q("landfire/vcc"), "fuels": q("landfire/fuels")},
     "cards": [
         {"type": "number", "query": "evt_summary", "field": "frac_tree", "label": "Burned ground mapped as forest in 2024", "format": "pct"},
         {"type": "number", "query": "evt_summary", "field": "frac_shrub_herb", "label": "Mapped as shrub or herbaceous", "format": "pct"},
         {"type": "number", "query": "evt_summary", "field": "frac_exotic", "label": "Mapped as exotic grasses and forbs", "format": "pct",
          "detail_field": "acres_exotic", "detail_format": "acres"},
         {"type": "bar", "query": "evt", "title": "Vegetation on burned ground, LANDFIRE 2024", "category": "vegetation", "limit": 12,
          "series": [{"field": "acres", "label": "Acres", "color": "#8d6e63"}], "format": "acres", "label_width": 170},
         {"type": "bar", "query": "vcc", "title": "Departure from the historical fire regime on burned ground", "category": "departure",
          "sort": False, "series": [{"field": "acres", "label": "Acres", "color": "#bf360c"}], "format": "acres", "label_width": 220},
         {"type": "bar", "query": "fuels", "title": "Surface fuels on ground not burned since 1984", "category": "fuel", "sort": False,
          "series": [{"field": "acres_unburned", "label": "Not burned since 1984", "color": "#5d4037"},
                     {"field": "acres_burned", "label": "Burned in the window", "color": "#ff8a65"}],
          "format": "acres", "label_width": 150, "when": when(AREA_KINDS)},
     ]},
    {"id": "hazard", "label": "Hazard and risk", "color": "#e65100", "when": when(AREA_KINDS),
     "blurb": "How likely and how intense fire is across the whole subject, burned or not, and where it would reach homes.",
     "method": "Wildfire Hazard Potential 2023 (USDA Forest Service, 270 m, conterminous United States), classified, over every cell of the subject; WHP describes fuels, topography and weather, not what is there to lose. Burn probability (the modelled annual chance of burning) and conditional flame length (mean flame length if a fire occurs, in feet) are from Wildfire Risk to Communities v2 (30 m), averaged over the subject's resolution-8 cells. Housing-unit risk is mapped only where housing density is above zero, so its share is the share of the subject where homes are exposed.",
     "queries": {"whp": q("hazard/whp"), "risk": q("hazard/risk")},
     "cards": [
         {"type": "number", "query": "whp", "field": "frac_high", "label": "High or very high hazard", "format": "pct",
          "detail_field": "high_acres", "detail_format": "acres"},
         {"type": "number", "query": "risk", "field": "mean_bp", "label": "Mean annual burn probability", "format": "pct"},
         {"type": "number", "query": "risk", "field": "mean_cfl", "label": "Mean conditional flame length (ft)", "format": "num1"},
         {"type": "number", "query": "risk", "field": "frac_housing", "label": "Ground with homes at risk", "format": "pct"},
         {"type": "bar", "query": "whp", "title": "Wildfire Hazard Potential 2023", "category": "class", "sort": False,
          "series": [{"field": "acres", "label": "Acres", "color": "#e65100"}], "format": "acres"},
     ]},
    {"id": "recovery", "label": "Land cover since the fire", "color": "#2e7d32", "when": when(FIRE_KINDS),
     "blurb": "How much of the burned ground was forest before its fire, how much is forest now, and what the lost forest has become.",
     "method": "Annual NLCD Collection 1.2 (USGS/MRLC), 30 m, conterminous United States, as the dominant class in each H3 resolution-10 cell. Each burned cell is dated by its latest fire in the report's years and compared in the last NLCD map year before that fire (map years 1985, 1990, 1994, 1996, 1998, 2000, 2001, 2005, 2010, then annually from 2015) and in 2025. Forest is NLCD classes 41–43 (deciduous, evergreen, mixed). Fires before 1986 have no pre-fire map, so they are left out. Shrub and grass are a normal stage after stand-replacing fire; a forest share that stays low many years on is a sign of slow or failed recovery, not proof of it.",
     "queries": {"summary": q("recovery/summary"), "fate": q("recovery/fate")},
     "cards": [
         {"type": "number", "query": "summary", "field": "frac_forest_before", "label": "Burned ground that was forest before its fire",
          "format": "pct", "detail_field": "acres_compared", "detail_template": "of {} compared", "detail_format": "acres"},
         {"type": "number", "query": "summary", "field": "frac_forest_now", "label": "Forest in 2025", "format": "pct"},
         {"type": "number", "query": "summary", "field": "frac_forest_lost", "label": "Pre-fire forest that is not forest in 2025",
          "format": "pct", "detail_field": "acres_forest_lost", "detail_format": "acres"},
         {"type": "bar", "query": "fate", "title": "Pre-fire forest by its 2025 land cover", "category": "cover",
          "series": [{"field": "acres", "label": "Acres", "color": "#2e7d32"}], "format": "acres", "label_width": 150},
     ]},
    {"id": "protection", "label": "Land status", "color": "#1b6e3a", "when": when(FIRE_KINDS),
     "blurb": "Who manages the burned ground, and how much of it is protected for biodiversity, managed for multiple use, or private.",
     "method": "PAD-US 4.1. GAP 1–2 (managed for biodiversity; GAP 1 lets natural disturbance proceed) is from the Combined layer, where designations such as wilderness overlay fee ownership. Every other status and the manager are from the Fee layer, since Combined also holds national forest proclamation boundaries, which would label private inholdings GAP 4. GAP 3 is multiple use and GAP 4 has no known mandate. Ground in no fee area is mostly private land.",
     "queries": {"gap": q("protection/gap"), "manager": q("protection/manager")},
     "cards": [
         {"type": "number", "query": "gap", "field": "frac_gap12", "label": "Protected for biodiversity (GAP 1–2)", "format": "pct",
          "detail_field": "gap12_acres", "detail_format": "acres"},
         {"type": "number", "query": "gap", "field": "frac_gap3", "label": "Multiple use (GAP 3)", "format": "pct",
          "detail_field": "gap3_acres", "detail_format": "acres"},
         {"type": "number", "query": "gap", "field": "frac_none", "label": "In no PAD-US fee area (mostly private)", "format": "pct",
          "detail_field": "none_acres", "detail_format": "acres"},
         {"type": "bar", "query": "manager", "title": "Burned ground by manager", "category": "manager", "limit": 12,
          "series": [{"field": "acres", "label": "Acres", "color": "#1b6e3a"}], "format": "acres", "label_width": 210},
     ]},
    {"id": "communities", "label": "Communities", "color": "#1565c0", "when": when(FIRE_KINDS),
     "blurb": "How much of the burned ground lies in the wildland-urban interface, the homes in the blocks the fires reached, and what incident reports recorded.",
     "method": "SILVIS Lab wildland-urban interface 2020 (version 4), mapped by census block and indexed at resolution 10. Intermix is housing among wildland vegetation; interface is housing next to a large area of it. Housing units and people are the 2020 Census counts of every WUI block the burned ground touches, counted whole, so they are homes near the fires, not homes inside perimeters and not homes lost. Structures destroyed, fatalities and evacuations are from ICS-209-PLUS incident reports (1999–2020) whose point of origin falls on the burned ground (joined at resolution 8) in the same years; incidents before 1999 or after 2020 are not counted.",
     "queries": {"wui": q("communities/wui"), "housing": q("communities/housing"), "ics": q("communities/ics")},
     "cards": [
         {"type": "number", "query": "wui", "field": "frac_wui", "label": "Burned ground in the WUI", "format": "pct",
          "detail_field": "wui_acres", "detail_format": "acres"},
         {"type": "number", "query": "housing", "field": "housing_units", "label": "Housing units in the WUI blocks burned into", "format": "int"},
         {"type": "number", "query": "ics", "field": "destroyed", "label": "Structures destroyed (ICS-209-PLUS, to 2020)", "format": "int",
          "detail_field": "n_incidents", "detail_template": "in {} incident reports", "detail_format": "int"},
         {"type": "number", "query": "ics", "field": "fatalities", "label": "Fatalities (ICS-209-PLUS, to 2020)", "format": "int"},
         {"type": "bar", "query": "wui", "title": "Burned ground by wildland-urban interface class", "category": "wui",
          "series": [{"field": "acres", "label": "Acres", "color": "#1565c0"}], "format": "acres", "label_width": 230},
     ]},
    {"id": "treatments", "label": "Treated before it burned", "color": "#00695c", "when": when(FIRE_KINDS),
     "blurb": "How much of the burned ground had a recorded fuel treatment in the ten years before its fire, and whether it burned less severely.",
     "method": "The TWIG interagency fuel treatment index (Southwest Ecological Restoration Institutes, 2026-08), which compiles Forest Service FACTS, NFPORS, the National Association of State Foresters and IFPRS. A burned resolution-10 cell is treated when a completed treatment polygon (mechanical, planned ignition, chemical, biological or other; managed wildfire is left out) covers it with a date in the ten years before the cell's latest fire in the window. A polygon marks where work was recorded, not how thoroughly it was done, and records are sparse before about 2000, so treated ground is a lower bound for early fires. High-severity shares are of MTBS-mapped ground. Treated and untreated ground differ in more than treatment (where agencies treat, weather on the day), so the comparison is descriptive, not an effect of treatment.",
     "queries": {"before": q("treatments/before"), "categories": q("treatments/categories")},
     "cards": [
         {"type": "number", "query": "before", "field": "frac", "label": "Burned ground treated in the 10 years before",
          "format": "pct", "row": {"ground": "Treated in the 10 years before"}, "detail_field": "acres", "detail_format": "acres"},
         {"type": "bar", "query": "before", "title": "High-severity share, treated and untreated ground", "category": "ground", "sort": False,
          "series": [{"field": "frac_high", "label": "High severity", "color": "#7f1d1d"}], "format": "pct", "label_width": 200},
         {"type": "bar", "query": "categories", "title": "Treatments on the burned ground, ten years before", "category": "category",
          "series": [{"field": "acres", "label": "Acres", "color": "#00695c"}], "format": "acres"},
     ]},
    {"id": "records", "label": "Fire records", "color": "#5d4037", "when": when(FIRE_KINDS),
     "blurb": "The same fires as other national wildfire products record them, all queried in place.",
     "method": "Events in each product whose footprint (USGS combined, FIRED) or point of origin (FPA-FOD, ICS-209-PLUS) falls on the burned ground, in the years the counted fires burned. USGS combined, FIRED and ICS-209-PLUS are joined at resolution 8 (about 180 acres), FPA-FOD at resolution 10. Each product covers different years, listed beside it.",
     "queries": {"products": q("records/products")},
     "cards": [
         {"type": "table", "query": "products", "title": "National wildfire products",
          "columns": [{"field": "product", "label": "Product"}, {"field": "years", "label": "Years"},
                      {"field": "records", "label": "Records", "format": "int"}, {"field": "what", "label": "What it adds"}]},
     ]},
    {"id": "plan_area", "label": "Planning area", "color": "#33691e", "in_menu": False, "when": when(PLAN_KINDS),
     "blurb": "The planning area as ForSys treatment units: resolution-8 hexagons of about 182 acres, screened for land status, recent fire and canopy.",
     "method": "Every resolution-8 H3 cell in the subject is a planning unit. Land status is PAD-US 4.1: with 'Multiple-use public (GAP 3)' only units with GAP 3 fee land are planned. A unit touching GAP 1 land, wilderness, wilderness study areas, research natural areas or IUCN Ia–Ib reserves is left out whole (no mechanical treatment), as is GAP 2 land unless it is included. A unit inside an MTBS perimeter (any type) since the chosen year is left out, since fire has already reduced its fuel. Canopy is LANDFIRE 2024 forest canopy cover averaged over the unit, with non-forest as zero. Valid seeds are eligible units whose whole k-ring project is eligible. Land shares are of all planning units: a unit with GAP 1 or 2 land counts as protected, and a unit with no PAD-US fee land at all as private, so private land in units shared with public land is not counted there.",
     "queries": {"funnel": q("plan/funnel"), "steps": q("plan/steps")},
     "cards": [
         {"type": "number", "query": "funnel", "field": "acres", "label": "Planning area", "format": "acres",
          "detail_field": "units", "detail_template": "{} units", "detail_format": "int"},
         {"type": "number", "query": "funnel", "field": "eligible_acres", "label": "Eligible for treatment", "format": "acres",
          "detail_field": "eligible", "detail_template": "{} units", "detail_format": "int"},
         {"type": "number", "query": "funnel", "field": "frac_gap3", "label": "Multiple-use land (GAP 3)", "format": "pct"},
         {"type": "number", "query": "funnel", "field": "frac_gap12", "label": "Protected (GAP 1–2)", "format": "pct"},
         {"type": "number", "query": "funnel", "field": "frac_private", "label": "Units with no PAD-US fee land (private)", "format": "pct"},
         {"type": "bar", "query": "steps", "title": "Planning units left after each screen", "category": "step", "sort": False,
          "series": [{"field": "units", "label": "Units", "color": "#33691e"}], "format": "int", "label_width": 210},
     ]},
    {"id": "projects", "label": "Project areas", "color": "#bf360c", "when": when(PLAN_KINDS),
     "blurb": "Project areas ranked by the ForSys greedy spatial heuristic, under the weights set above.",
     "method": "ForSys builds project areas greedily rather than by mathematical programming, and every stage here is one SQL statement. Each eligible unit's priority is the weighted mean of three scores, each scaled 0–1 by its maximum among the planning area's eligible units: housing density (SILVIS 2020) within 5 rings (about 4.6 km), log-scaled, since forest units are mostly uninhabited themselves; Wildfire Hazard Potential 2023, log-scaled; and irrecoverable carbon 2024 (Conservation International, CC BY-NC 4.0). Every eligible unit is scored as the seed of a compact k-ring project, kept only when the whole ring is eligible. The best seed is taken, every seed within 2k grid steps is rejected so no two projects overlap, and the step repeats. The score is a project's summed priority. Treated since 2015 is the share of a project's units with a completed TWIG treatment since 2015. The result is a reproducible ordering under the chosen weights, with no optimality guarantee; it is not a treatment prescription, which needs field review, NEPA and local knowledge. Ask the chat to draw the project areas on the map.",
     "queries": {"projects": q("plan/projects")},
     "cards": [
         {"type": "bar", "query": "projects", "title": "Project areas by score", "category": "proj", "sort": False,
          "series": [{"field": "patch_score", "label": "Score", "color": "#bf360c"}], "format": "num1"},
         {"type": "table", "query": "projects", "title": "Project areas in the order chosen",
          "columns": [{"field": "proj", "label": "Rank"}, {"field": "patch_score", "label": "Score", "format": "num1"},
                      {"field": "lat", "label": "Lat"}, {"field": "lng", "label": "Lon"},
                      {"field": "acres", "label": "Acres", "format": "acres"},
                      {"field": "hu_den_nearby", "label": "Homes per km² nearby", "format": "num1"},
                      {"field": "whp", "label": "Hazard (WHP)", "format": "int"},
                      {"field": "canopy", "label": "Canopy %", "format": "num1"},
                      {"field": "frac_treated_since_2015", "label": "Treated since 2015", "format": "pct"}]},
     ]},
]

def vec(cid, url, asset, name, group, visible=False, **kw):
    a = {"id": asset, "display_name": name, "group": group, "visible": visible}
    a.update(kw)
    return {"collection_id": cid, "collection_url": url, "assets": [a]}

def cog(cid, url, asset, name, group, **kw):
    a = {"id": asset, "display_name": name, "group": group, "visible": False}
    a.update(kw)
    return {"collection_id": cid, "collection_url": url, "assets": [a]}

def lf(v, name, **kw):
    return cog(f"landfire/landfire-2024-{v}", f"{S3}/public-landfire/landfire-2024-{v}/collection.json", f"{v}-cog",
               f"{name} (LANDFIRE 2024)", "Vegetation and fuels (LANDFIRE)", **kw)

sev_years = [y for y in range(2024, 1983, -1) if y not in (2004, 2017)]
collections = [
    vec("fire/mtbs-perimeters-1984-2024", f"{S3}/public-fire/mtbs-perimeters-1984-2024/collection.json",
        "mtbs-perimeters-1984-2024-pmtiles", "Fire perimeters, MTBS (1984–2024; follows Fire years)", "Fire history", True,
        tooltip_fields=["Incid_Name", "Incid_Type", "Ig_Date", "BurnBndAc"], default_filter=YEAR_FILTER),
    vec("fire/usgs-fires-2021/combined", f"{S3}/public-fire/usgs-fires-2021/combined/collection.json",
        "combined-pmtiles", "Fire perimeters, USGS combined (1878–2020)", "Fire history",
        tooltip_fields=["Listed_Fire_Names", "Fire_Year", "Assigned_Fire_Type", "GIS_Acres"]),
    vec("fire/fpa-fod-1992-2024", f"{S3}/public-fire/fpa-fod-1992-2024/collection.json",
        "fpa-fod-1992-2024-pmtiles", "Ignitions, FPA-FOD (1992–2024)", "Fire history",
        tooltip_fields=["FIRE_NAME", "FIRE_YEAR", "NWCG_GENERAL_CAUSE", "FIRE_SIZE"]),
    cog("fire/mtbs-severity-1984-2024-conus", f"{S3}/public-fire/mtbs-severity-1984-2024-conus/collection.json",
        "mtbs-severity-conus-cog-2024", "Burn severity, MTBS (by year)", "Fire history",
        versions=[{"label": str(y), "asset_id": f"mtbs-severity-conus-cog-{y}"} for y in sev_years]),
    cog("fire/whp-2023-classified-conus", f"{S3}/public-fire/whp-2023-classified-conus/collection.json",
        "whp-2023-classified-conus-cog", "Wildfire hazard potential (2023)", "Hazard and risk"),
    cog("fire/wrc-2-bp-conus", f"{S3}/public-fire/wrc-2-bp-conus/collection.json",
        "wrc-2-bp-conus-cog", "Burn probability (Wildfire Risk to Communities)", "Hazard and risk"),
    cog("fire/wrc-2-cfl-conus", f"{S3}/public-fire/wrc-2-cfl-conus/collection.json",
        "wrc-2-cfl-conus-cog", "Conditional flame length (Wildfire Risk to Communities)", "Hazard and risk"),
    cog("fire/wrc-2-pa-hurisk-conus", f"{S3}/public-fire/wrc-2-pa-hurisk-conus/collection.json",
        "wrc-2-pa-hurisk-conus-cog", "Risk to homes (Wildfire Risk to Communities)", "Hazard and risk"),
    cog("fire/wrc-2-exposure-conus", f"{S3}/public-fire/wrc-2-exposure-conus/collection.json",
        "wrc-2-exposure-conus-cog", "Exposure type (Wildfire Risk to Communities)", "Hazard and risk"),
    vec("wui", f"{S3}/public-wui/collection.json", "wui-2020-pmtiles",
        "Wildland-urban interface (SILVIS 2020)", "Hazard and risk",
        default_filter=["!=", ["get", "WUIFLAG2020"], 0],
        tooltip_fields=["WUICLASS2020", "HUDEN2020", "POP2020", "STATE"]),
    lf("vcc", "Vegetation condition class"),
    lf("fbfm40", "Surface fuels, 40 Scott and Burgan models"),
    lf("fbfm13", "Surface fuels, 13 Anderson models"),
    lf("cc", "Forest canopy cover"),
    lf("ch", "Forest canopy height"),
    lf("cbh", "Forest canopy base height"),
    lf("cbd", "Forest canopy bulk density"),
    lf("fvc", "Fuel vegetation cover"),
    lf("fvh", "Fuel vegetation height"),
    lf("evh", "Existing vegetation height"),
    vec("fire/twig-treatment-index-2026-08", f"{S3}/public-fire/twig-treatment-index-2026-08/collection.json",
        "twig-treatment-index-2026-08-pmtiles", "Fuel treatments, interagency (TWIG)", "Treatments",
        default_filter=["==", ["get", "status"], "Completed"],
        tooltip_fields=["twig_category", "activity", "treatment_date", "agency", "acres"]),
    vec("facts/common-attributes-2026-06", f"{S3}/public-facts/common-attributes-2026-06/collection.json",
        "common-attributes-2026-06-pmtiles", "Forest Service fuels treatments, FACTS (2015+)", "Treatments",
        default_filter=["all", ["match", ["get", "PURPOSE_CODE"], ["FUEL", "FTI", "FTM", "FTF"], True, False],
                        [">=", ["get", "FISCAL_YEAR_COMPLETED"], 2015]],
        tooltip_fields=["ACTIVITY", "PURPOSE_CODE", "FISCAL_YEAR_COMPLETED", "GIS_ACRES", "ADMIN_FOREST"]),
    {"collection_id": "padus/padus-4-1/combined",
     "collection_url": f"{S3}/public-padus/padus-4-1/combined/collection.json",
     "assets": [
         {"id": "combined-pmtiles", "alias": "gap1-no-mech", "display_name": "GAP 1 and wilderness: no mechanical treatment",
          "group": "Land status", "visible": False,
          "default_style": {"fill-color": "#4A148C", "fill-opacity": 0.45},
          "outline_style": {"line-color": "#4A148C", "line-width": 0.8},
          "default_filter": ["any", ["==", ["get", "GAP_Sts"], "1"],
                             ["match", ["get", "Des_Tp"], ["WA", "SW", "RNA"], True, False],
                             ["match", ["get", "IUCN_Cat"], ["Ia", "Ib"], True, False]],
          "tooltip_fields": ["Unit_Nm", "GAP_Sts", "Des_Tp", "IUCN_Cat", "Mang_Name"]},
         {"id": "combined-pmtiles", "alias": "gap2", "display_name": "GAP 2: managed for biodiversity, fire suppressed",
          "group": "Land status", "visible": False,
          "default_style": {"fill-color": "#00695C", "fill-opacity": 0.4},
          "outline_style": {"line-color": "#00695C", "line-width": 0.8},
          "default_filter": ["==", ["get", "GAP_Sts"], "2"],
          "tooltip_fields": ["Unit_Nm", "GAP_Sts", "Des_Tp", "Mang_Name", "Own_Type"]},
     ]},
    vec("usfs/administrative-forest", f"{S3}/public-usfs/administrative-forest/collection.json",
        "administrative-forest-pmtiles", "National forest boundaries", "Land status",
        tooltip_fields=["FORESTNAME", "REGION", "GIS_ACRES"]),
    vec("usfs/roadless-areas-2001", f"{S3}/public-usfs/roadless-areas-2001/collection.json",
        "roadless-areas-2001-pmtiles", "Inventoried roadless areas (2001)", "Land status",
        tooltip_fields=["NAME", "FOREST", "CATEGORY", "ACRES"]),
    vec("usgs-wbd/wbd/hu12", f"{S3}/public-usgs-wbd/wbd/hu12/collection.json", "hu12-pmtiles",
        "HUC12 subwatersheds", "Boundaries", tooltip_fields=["name", "huc12", "areaacres", "states"]),
    vec("census/census-2024/state", f"{S3}/public-census/census-2024/state/collection.json", "state-pmtiles",
        "States", "Boundaries", tooltip_fields=["NAME", "STUSPS"]),
    vec("census/census-2024/county", f"{S3}/public-census/census-2024/county/collection.json", "county-pmtiles",
        "Counties", "Boundaries", tooltip_fields=["NAMELSAD", "GEOID"]),
    cog("carbon", f"{S3}/public-carbon/collection.json", "v2-irrecoverable-2024-cog",
        "Irrecoverable carbon 2024 (Mg C/ha)", "Land cover", legend_label="Mg C / ha"),
    {"collection_id": "land-cover/nlcd", "collection_url": f"{S3}/public-land-cover/nlcd/collection.json",
     "assets": [{"id": "nlcd-cog-2025", "display_name": "Land cover by year (Annual NLCD 1985–2025)", "group": "Land cover",
                 "visible": False,
                 "versions": [{"label": str(y), "asset_id": f"nlcd-cog-{y}"} for y in
                              [2025, 2024, 2023, 2022, 2021, 2020, 2019, 2018, 2017, 2016, 2015, 2010, 2005, 2001,
                               2000, 1998, 1996, 1994, 1990, 1985]]}]},
    vec("usfs/ids-damage-1997-2025", f"{S3}/public-usfs/ids-damage-1997-2025/collection.json",
        "ids-damage-1997-2025-pmtiles", "Insect and disease damage (USFS aerial survey)", "Land cover",
        tooltip_fields=None),
]

plugins = [
    {"url": f"{GLEN}/core/plugins/mcp.js",
     "options": {"servers": [{"url": f"{HOST}/api/mcp", "prompt": "geospatial-analyst"},
                             # glen-mcp-opt: plan_projects (greedy or exact selection) and
                             # solve_model. Optional, so the app starts without it. Called through
                             # nginx, which adds this app's token: the server refuses a call without it.
                             {"url": f"{HOST}/api/mcp-opt", "optional": True}]}},
    # The Plan tab's project areas on the map, rebuilt with the subject and the settings (glen#626).
    {"url": f"{GLEN}/core/plugins/hex.js",
     "options": {"layers": [{"layer_id": "plan-projects", "display_name": "Project areas (rank)",
                             "sql": "\n".join(l for l in (APP / "sql/plan/project_cells.sql").read_text().splitlines()
                                               if not l.lstrip().startswith("--")),
                             "agg": "MIN", "value_column": "proj", "when": {"tab": "plan"}}]}},
    f"{GLEN}/core/plugins/charts.js",
    f"{GLEN}/core/plugins/draw.js",
    {"url": f"{GLEN}/core/plugins/uploads.js", "options": {}},
    {"url": f"{GLEN}/core/plugins/controls.js", "options": {"controls": controls}},
    {"url": f"{GLEN}/core/plugins/geolocate.js", "options": {"button": True, "agent_tool": False}},
]

cfg = {
    "catalog": f"{S3}/public-data/stac/catalog.json",
    "titiler_url": "https://titiler.nrp-nautilus.io",
    "auto_approve": True,
    "header": {"enabled": True, "mode": "solid", "title": "Wildfire in the United States",
               "nav": [{"label": "About", "href": "about.html", "external": False, "icon": "info"},
                       {"label": "Data", "href": "#data", "external": False, "icon": "database"},
                       {"label": "Source", "href": "https://github.com/SchmidtDSE/us-wildfire", "external": True, "icon": "github"}]},
    "theme": {"mode": "light", "primary": "#b4441c"},
    "sidebar": {"default_width": 640},
    "view": {"center": [-98.5, 39.5], "zoom": 3.6},
    "default_basemap": "plain",
    "geocoder": {"provider": "nominatim", "search_box": True},
    "welcome": {
        "message": "I can help you explore where wildfire has burned across the United States, how severely, in what vegetation and fuels, near which communities, and where fuel treatments came before it. I can also build a fuel-treatment plan with the ForSys greedy heuristic, run as SQL, for a national forest, a subwatershed or an area you draw. The Fires and Plan tabs hold the same analyses as fixed reports. Try asking:",
        "examples": [
            "Which states had the most burned acres between 2020 and 2024, and how much of it burned at high severity?",
            "How much of the burned ground in the Dixie Fire had a fuel treatment in the ten years before, and did it burn less severely?",
            "Which national forests have the most high-hazard ground that has not burned since 1984?",
            "Build a fuel treatment plan for Tahoe National Forest: 8 project areas, weight communities 0.4, hazard 0.35, carbon 0.25.",
            "Rerun the Tahoe plan weighting carbon at 0.6 and tell me which project areas changed.",
            "Which of the top project areas overlap fuel treatments already completed since 2015?",
        ]},
    "links": {"github": "https://github.com/SchmidtDSE/us-wildfire", "docs": "about.html", "carbon": True},
    "export": True,
    "max_queries_in_flight": 16,
    "format": {"pct_decimals": 1},
    "plugins": plugins,
    "tokens": {"FIRES": q("tokens/fires"), "PLAN_UNITS": q("tokens/plan_units"), "PLAN_FUNNEL": q("plan/funnel"),
               # the plan's project-area cells, for the agent's own SQL (glen#668)
               "PLAN_PROJECT_CELLS": q("plan/project_cells")},
    "subject": subject,
    "report": {
        "section_menu": True, "lazy": True,
        "title": [{"when": {"kind": "fire"}, "text": "{subject}"},
                  {"when": {"kind": "region"}, "text": "Wildfire in the United States, {years}"},
                  {"when": {"kind": PLAN_KINDS}, "text": "Fuel treatment plan for {subject}"},
                  {"text": "Wildfire in {subject}, {years}"}],
        "byline": "Boettiger Lab, UC Berkeley",
        "citation": "Boettiger Lab. {app}: {title}. Report generated {date}. {url}"},
    "sections": sections,
    "collections": collections,
}
for c in cfg["collections"]:
    for a in c["assets"]:
        if a.get("tooltip_fields") is None:
            a.pop("tooltip_fields", None)

(APP / "layers-input.json").write_text(json.dumps(cfg, indent=2, ensure_ascii=False) + "\n")
print("wrote layers-input.json")
