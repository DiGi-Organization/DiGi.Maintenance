# Licences - Data and Software

Terms of reuse for every external data source and third-party component of the DiGi GIS system, the licence of
the DiGi repositories, and the decisions that follow from them (DiGi-Organization/DiGi.Maintenance#17).
Written for the publication series *Publikacje GIS* (papers 01, 03, 10 and 11) and for any future commercial step.
The open building datasets compared with BDOT10k in paper 01 are in §2.1 (DiGi-Organization/DiGi.Maintenance#18).

> [!IMPORTANT]
> This is an engineering record, not legal advice. Before any commercial release, have the decisions in §4 reviewed.

| Field | Value |
|---|---|
| Checked | 2026-10-23; open building datasets (§2.1) 2026-11-07; Budynki3D 2026-12-29 |
| Current use | open source (GPL-3.0), public repositories, non-commercial; commercial use of some parts is not planned but not excluded |
| Open items | §5 |
| EPW source | energyplus.net weather pages (confirmed by the maintainer, 2026-10-23) |

## 1. DiGi repositories

All 74 repositories of DiGi-Organization carry **GPL-3.0** (`LICENSE` on the default branch, checked through
`GET repos/DiGi-Organization/<repo>/license`); 73 are public, `DiGi.Temp` is private. `gh repo list` shows an
empty licence field for every repository - read the per-repository endpoint instead.

## 2. Data sources

| Item | Provider | Licence / terms | URL | Checked | Obligations |
|---|---|---|---|---|---|
| BDOT10k (buildings, settlements, units, roads) | GUGiK | free of charge, no licence issued - Geodetic and Cartographic Law (Dz.U. 2024 poz. 1151) art. 40a(2)(1)(h), art. 40c(5) | [geoportal.gov.pl](https://www.geoportal.gov.pl/) | 2026-10-23 | name the source in publications (art. 40c(3)) |
| PRG (unit boundaries, address points) | GUGiK | as above - art. 40a(2)(1)(a) | as above | 2026-10-23 | as above |
| Orthophoto (WMS `StandardResolutionTime`) | GUGiK | as above - art. 40a(2)(1)(e) | [ORTO WMS](https://mapy.geoportal.gov.pl/wss/service/PZGIK/ORTO/WMS/StandardResolutionTime) | 2026-10-23 | as above |
| Terrain model (`GetHByXY`) | GUGiK | as above - art. 40a(2)(1)(d) | [geoportal.gov.pl](https://www.geoportal.gov.pl/) | 2026-10-23 | as above |
| Budynki3D, CityGML LoD1/LoD2 | GUGiK | GUGiK's own terms for the models (*Warunki wykorzystania danych zawierających modele trójwymiarowe budynków*): public sector information, reuse by anyone without any fees or restrictions, commercial use not excluded, under the conditions in *Obligations*; CC0 1.0 for what the re-use act does not regulate. The document cites the re-use act of 2016 (Dz.U. 2018 poz. 1243), since repealed by the open data act (Dz.U. 2021 poz. 1641), and the Geoportal page does not link it; that page says the models are free and may be used for any purpose. **Not named** in art. 40a(2)(1) | [terms (PDF)](https://integracja.gugik.gov.pl/Budynki3D/GUGiK_Licencja_na_Budynki3D.pdf), [modele 3D budynków](https://www.geoportal.gov.pl/pl/dane/inne-dane/modele-3d-budynkow/) | 2026-12-29 | when the data is passed on or published, processed or not: name the Główny Geodeta Kraju as holder and www.geoportal.gov.pl as source; give the date it was obtained; if processed, say what was changed and how; say it is not a public register, is for information only and gives no ground for a claim against the Główny Geodeta Kraju |
| Local Data Bank (BDL API) | GUS | CC BY 4.0 | [bdl.stat.gov.pl](https://bdl.stat.gov.pl/) | 2026-10-22 | attribution |
| NSP 2021, subject `P4386` "Mieszkania zamieszkane wg okresu budowy budynku" (`G645`, `K31`), level 6 (gmina), year 2021 | GUS (via BDL API) | CC BY 4.0 (as the BDL row above) | [bdl.stat.gov.pl](https://bdl.stat.gov.pl/) | 2026-11-19 | attribution: GUS, NSP 2021, via BDL |
| NSP 2021 population in a 1 km grid | GUS (Geostatistics Portal, INSPIRE ATOM) | portal terms: access "public and free of charge"; no licence or attribution clause named | [portal.geo.stat.gov.pl](https://portal.geo.stat.gov.pl/en/terms-and-conditions/) | 2026-10-23 | name GUS as the source |
| Typical meteorological years 1971–2000 (TLM1970) | ministry responsible for construction | **CC0 1.0** (dane.gov.pl dataset 797, modified 2024-03-19) | [dane.gov.pl/dataset/797](https://dane.gov.pl/en/dataset/797) | 2026-10-23 | none (citation good practice) |
| Typical meteorological years 2001–2020 (TLM2000) | P. Narowski, Warsaw University of Technology | freeware: free use and free redistribution for research, design and building-energy analysis, **unmodified only**; no sale or modification; commercial software or paid information services need the author's **written consent**; publications must cite the TLM2000 papers | [licence](http://fizyka-budowli.pl/license-caveat-emptor/) | 2026-10-23 | cite Narowski 2022 (*Instal* 10/2022, DOI 10.36119/15.2022.10.2; *COW* 9/2022, DOI 10.15199/9.2022.9.1) |
| EPW files in `epw_file` - IMGW family (`*_IMGW.epw`) | downloaded from the EnergyPlus weather pages (energyplus.net, Europe WMO region 6, Poland; the page has since been removed, the files are now hosted by Climate.OneBuilding.Org); derived from the ministry's 1971–2000 typical years | source data **CC0 1.0** (dane.gov.pl dataset 797); the EPW conversion carries no separate licence | [climate.onebuilding.org](https://climate.onebuilding.org/WMO_Region_6_Europe/POL_Poland/index.html) | 2026-10-23 | none (citation good practice). Committed as test fixtures: `DiGi.Test/files/POL_MZ_Warszawa-Chopina.Intl.AP.123750_IMGW.epw`, and `epw_file` 56 (Warszawa-Okecie) and 36 (Plock) as written by `DiGi.EPW.Modify.Write` in `DiGi.Test/files/EnergyPlus_Samples.zip` (DiGi-Organization/DiGi.EnergyPlus#1) |
| EPW files in `epw_file` - IWEC family (`*_IWEC.epw`) | same download; ASHRAE International Weather for Energy Calculations | **(c) 2001 ASHRAE, all rights reserved** "as noted in the License Agreement and Additional Conditions" (COMMENTS 1 line of every IWEC file) | [ashrae.org](https://www.ashrae.org/) | 2026-10-23 | use for calculations; **do not redistribute the files**; results computed from them may be published with the source named. The EnergyPlus comparison samples replace IWEC station 55 by IMGW 56 of the same WMO station for this reason (DiGi-Organization/DiGi.EnergyPlus#1) |
| Building regulations (U-value limits) | Journal of Laws | public law, not protected by copyright | [isap.sejm.gov.pl](https://isap.sejm.gov.pl/) | 2026-10-22 | none |

### 2.1 Open building datasets (paper 01)

These are the six datasets imported for comparison with BDOT10k (DiGi-Organization/DiGi.GIS.PostgreSQL#121, #126). The versions are the ones downloaded on 2026-11-07. URL, size and SHA-256 of every file are in the import manifest, and the `building_dataset` register stores the same release fields: version, download date, source URL, licence, observation date, file name and SHA-256. The licence terms were read from each provider's own page on 2026-11-07.

| Dataset | Version imported | Licence / terms | Source of the terms | Obligations |
|---|---|---|---|---|
| EUBUCCO | **v0.2**, Polish NUTS-2 files PL21, PL22, PL81, PL91, PL92 from `s3.eubucco.com/eubucco/v0.2/buildings/gpkg/`. The Zenodo record 10.5281/zenodo.7225259 holds **v0.1 only**. | **ODbL 1.0**. Two regional exceptions are listed by the provider: Prague (`geometry_source = gov-czechia-prague`) **CC BY-SA 2.0**, and Abruzzo (`gov-italy-abruzzo`) **CC BY-NC 2.0**. Neither occurs in the Polish files. | [docs.eubucco.com/latest/license](https://docs.eubucco.com/latest/license/) | Attribution; share-alike for a publicly used derived database. Cite Milojević-Dupont et al. 2023, *Scientific Data* 10:147 (the provider publishes no v0.2 citation). The Polish part is mixed: about 64–71 % `gov-poland` (Budynki3D GUGiK, so the GUGiK row in §2 also applies), 20–22 % `msft`, 9–14 % `osm` per NUTS-2 file. Exceptions travel per row as `Footprint.LicenceException`. |
| Overture Maps, buildings theme | **2026-10-21.0**, DuckDB extract of the pilot counties | **ODbL** (licence of the buildings theme) | [docs.overturemaps.org/attribution](https://docs.overturemaps.org/attribution/) | "© OpenStreetMap contributors, Overture Maps Foundation"; share-alike. Contributing sources keep their own terms (Esri Community Maps and Google Open Buildings CC BY 4.0). Overture lists Microsoft's footprints as ODbL, Microsoft's own current release says CDLA-Permissive 2.0 (below). |
| OpenStreetMap | Geofabrik **`poland-261106`** (replication timestamp 2026-11-06T21:21:21Z, sequence 4961) | **ODbL 1.0** (data) | [openstreetmap.org/copyright](https://www.openstreetmap.org/copyright) | Credit "© OpenStreetMap contributors" and state that the data is under ODbL; share-alike for derived databases |
| EU Digital Building Stock Model (DBSM) | **R2025**, `dbsm-poland-R2025.gpkg` (DOI 10.2905/JRC.D1NJ5GG) | **The provider's files disagree**: `licenseODbL.txt` says ODbL, `copyright.txt` says CC BY 4.0. Treated as **ODbL**, the stricter of the two, which its ODbL inputs (EUBUCCO, OSM) also impose (§5). | [DBSM_Europe_R2025](https://jeodpp.jrc.ec.europa.eu/ftp/jrc-opendata/DBSM/DBSM_Europe_R2025/) (`copyright.txt`, `licenseODbL.txt`, `Changelog_DBSMR2025.txt`) | "© European Union, 1995-2026"; indicate changes; share-alike; cite JRC report JRC142133 (DOI 10.2760/0629989). The R2025 changelog removed the Prague and Abruzzo sources to simplify licensing. |
| Microsoft Global ML Building Footprints | data release **2026-02-03** (catalog `dataset-links.csv` last modified 2026-02-25; 26 Polish quadkey files) | **CDLA-Permissive 2.0** | [github.com/microsoft/GlobalMLBuildingFootprints](https://github.com/microsoft/GlobalMLBuildingFootprints) | No attribution clause required; name the source as good practice. No share-alike. Older releases were distributed under ODbL, which is how Overture still lists them, so record the release. |
| GHS-OBAT | **R2024A**, epoch 2020, `GHS_OBAT_GPKG_POL_E2020_R2024A_V1_0.gpkg` | **CC BY 4.0** is the only licence in the provider's `copyright.txt`. Its building identifiers and geometry derive from Overture 2024-07-22.0, which is ODbL (§5). | [GHS_OBAT_GLOBE_R2024A/copyright.txt](https://jeodpp.jrc.ec.europa.eu/ftp/jrc-opendata/GHSL/GHS_OBAT_GLOBE_R2024A/copyright.txt) | "© European Union"; credit and indicate changes. Its `overture_id` values are Overture 2024-07-22.0 identifiers and do not join to the 2026-10-21.0 release. |

The datasets are not independent: Overture and DBSM incorporate OSM and Microsoft, EUBUCCO v0.2 incorporates OSM and Microsoft for Poland, and GHS-OBAT is derived from Overture. Their licences therefore stack (§4.4).

### 2.2 BDL data — NSP 2021 construction-period variables

The NSP 2021 subject `P4386` row above is used for the fallback year built (DiGi-Organization/DiGi.GIS.Analytical#17): buildings predicted as 2008 take the median construction year of their gmina's occupied dwellings from this subject. Only the 10 dwelling variables are read; the floor-area (+1) and population (+2) variants of each period are not. Variable IDs, period bounds, and unit (count) were read from BDL on 2026-11-19.

| Period (as published) | Dwelling variable ID |
|---|---|
| total | 1723518 |
| before 1918 | 1723521 |
| 1918–1944 | 1723524 |
| 1945–1970 | 1723527 |
| 1971–1978 | 1723530 |
| 1979–1988 | 1723533 |
| 1989–2002 | 1723536 |
| 2003–2011 | 1723539 |
| 2012–2016 | 1723542 |
| 2017–2021 | 1723545 |

## 3. Third-party software

Licences read from NuGet metadata, the projects' `LICENSE` files and PyPI / Hugging Face on 2026-10-23.

| Component | Used in | Licence | Note |
|---|---|---|---|
| **ultralytics** 8.4 (YOLO training, export) and the YOLO base weights | `DiGi.YOLO` (training and export scripts), `DiGi.GIS.YOLO.UI`, `DiGi.YOLO.ONNX` (runs the exported model) | **AGPL-3.0** | Ultralytics treats trained models as covered too - see §4 |
| **Emgu.CV** 4.12 (+ `runtime.windows`) | `DiGi.Emgu.CV`, `DiGi.GIS.Emgu.CV`, `DiGi.GIS.IO` (deployed API) | **GPL-3.0 or commercial** (dual) | see §4 |
| SolarCalculator 3.6 | `DiGi.Solar` (sun position) | LGPL-3.0-or-later | linked as a separate assembly |
| ProjNET4GeoAPI 1.4 | coordinate transformation | LGPL-2.1 | linked as a separate assembly |
| Grasshopper / RhinoCommon | `*.Rhino` plug-ins | McNeel SDK terms; Rhino licence per user | not part of the server |
| Microsoft.ML 5.0, ML.LightGbm, ML.OneDal | `DiGi.GIS.ML` | MIT | |
| Microsoft.ML.OnnxRuntime 1.29 | `DiGi.YOLO.ONNX` (inference) | MIT | |
| Laya 0.4 (Python) and its model | `DiGi.Laya` | Apache-2.0 (package and Hugging Face model) | |
| **EnergyPlus** 26.2 (simulation engine, installed separately) | `DiGi.EnergyPlus` (writes its IDF input, runs its command line, reads its output; DiGi-Organization/DiGi.EnergyPlus#1) | **BSD-3-Clause plus a clause (4) on the EnergyPlus name** (`LICENSE.txt` of NREL/EnergyPlus; GitHub reports `NOASSERTION`), read 2026-11-19 | not linked and not distributed; a stand-alone copy must be called "EnergyPlus version X"; the name may not be used in a product name without the U.S. DOE's written consent - see §5 |
| PyTorch, ONNX, onnxslim (Python) | training / export | BSD-3-Clause, Apache-2.0, MIT | |
| ComputeSharp 3.2 | `DiGi.ComputeSharp`, `DiGi.Solar` (GPU) | MIT | |
| NetTopologySuite 2.6 | geometry | BSD-3-Clause | |
| Npgsql 10.0 | PostgreSQL access | PostgreSQL licence | |
| MathNet.Numerics 5.0, SharpGLTF.Toolkit 1.0, Newtonsoft.Json 13, OsmSharp 6.2, Plotly.NET 3.0, LiveCharts.Wpf.Core 0.9, LibGit2Sharp 0.31, Swashbuckle.AspNetCore 10.2, Microsoft.* / System.* | various | MIT | |
| QuikGraph 2.5 | graphs | MS-PL | |
| IronPython 3.4, Serilog sinks/extensions | scripting, logging | Apache-2.0 | |
| three.js 0.170, three-mesh-bvh 0.8 (CDN) | `DiGi.GIS.WebAPI.UI` viewer | MIT | |
| xunit, Xunit.SkippableFact, coverlet, Microsoft.NET.Test.Sdk | tests only | Apache-2.0, MS-PL, MIT | not distributed |

## 4. Decisions

### 4.1 Now: open source, non-commercial

- **Emgu.CV** is used under its **GPL-3.0** option. DiGi is GPL-3.0 and public, which satisfies it; no commercial licence is needed.
- **ultralytics** and the trained detector are used under **AGPL-3.0**. GPL-3.0 code may be combined with AGPL-3.0 code (GPL-3.0 §13). Training scripts and `model.pt` / the ONNX export are published under AGPL-3.0. Because the deployed portal runs the detector for users over the network, the portal states where the source is (the public GitHub repositories) - the AGPL network clause.
- **TLM2000** is used for research only and redistributed, if at all, unmodified with the citation.
- **Weather files** of unclear terms (IWEC-derived) are referenced, not redistributed.

### 4.2 If a part becomes commercial

What changes depends on the form:

| Form | GPL-3.0 code incl. Emgu.CV (GPL) | ultralytics / detector (AGPL) | TLM2000 | Geodetic data |
|---|---|---|---|---|
| **Paid web service** (nothing distributed to the customer) | no obligation beyond the licence: GPL is triggered by distribution, not by network use | source of the AGPL parts must be offered to the service's users - or buy an **Ultralytics Enterprise** licence, or retrain on an Apache-2.0 detector (e.g. RT-DETR, D-FINE) | **written consent** of the author | free, attribution; Budynki3D with the notice of §2 |
| **Distributed closed software** (desktop / tray application sold) | own code: the copyright holder may dual-license it; Emgu.CV: **commercial licence** or replace with an Apache-2.0 binding (e.g. OpenCvSharp); LGPL parts (SolarCalculator, ProjNET) stay separate replaceable assemblies | as above | as above | as above |

Keeping image processing behind `DiGi.Emgu.CV` / `DiGi.GIS.Emgu.CV` and inference behind `DiGi.YOLO.ONNX` keeps both replaceable without touching the rest of the system.

### 4.3 Derived data

Derived building-level values released by the project (paper 11: occupancy, first-appearance year, envelope areas, irradiation and the typology classes) are published under **CC BY 4.0** (decided by the maintainer, 2026-10-23). The release names its sources as the geodetic law and the GUS terms require (GUGiK: BDOT10k, PRG, orthophoto, terrain model, Budynki3D; GUS), states which values are estimates, and does not include weather files: values that depend on weather are computed from the IMGW-family files (CC0 source), not from IWEC. Where values come from Budynki3D, the release also carries the notice of §2.

### 4.4 Open building datasets: CC BY 4.0 does not cover ODbL joins

The CC BY 4.0 release of §4.3 **cannot cover object-level data joined with an ODbL dataset**: EUBUCCO, Overture, OSM, DBSM and anything derived from them. ODbL §4.4 requires a publicly used derivative database to stay under ODbL (share-alike), and CC BY 4.0 imposes no such condition. Therefore:

- `building_dataset_match` link rows, matched footprints and any per-building value computed from an ODbL geometry stay **ODbL** and are not released under CC BY 4.0. If published, they go out as a separate ODbL database with the attribution of §2.1.
- **Paper 01 publishes aggregates only**: completeness, built-up area, distances and roof area per unit and per grid cell. Under ODbL §4.3 these are *Produced Works*, which need the attribution notice but not share-alike.
- Microsoft (CDLA-Permissive 2.0) and GHS-OBAT (CC BY 4.0 as stated by the provider) do not impose share-alike on their own. GHS-OBAT still links to ODbL Overture identifiers, so joins through `overture_id` follow the Overture terms.

## 5. Open items

1. ~~**IWEC sample file in public repositories**~~ - resolved 2026-10-23 (DiGi-Organization/DiGi.Test#4): `POL_Warsaw.123750_IWEC.epw` replaced in `DiGi.Test/files` and `DiGi.EPW/documentation/samples` by `POL_MZ_Warszawa-Chopina.Intl.AP.123750_IMGW.epw` (same station, CC0 source). The IWEC file remains in the git history of both repositories; removing it would need a history rewrite.
2. **Budynki3D terms** - GUGiK's terms (§2) allow reuse. Open: confirm with GUGiK (foto@gugik.gov.pl) that they are still in force, as they cite a repealed act, and show their notice wherever the models, or data derived from them, are passed on or published.
3. **DBSM R2025 licence conflict** - `copyright.txt` (CC BY 4.0) and `licenseODbL.txt` (ODbL) disagree. The register treats the release as ODbL. Ask the JRC (DBSM contact) which one governs before releasing any object-level DBSM derivative.
4. **GHS-OBAT licence** - the provider states CC BY 4.0 only, although the geometry and identifiers come from ODbL Overture 2024-07-22.0. Confirm with the JRC (GHSL) whether the per-building files carry ODbL obligations. Until then, keep object-level GHS-OBAT joins under ODbL (§4.4).
5. **EnergyPlus name in a repository name** - clause (4) of the EnergyPlus licence forbids using "EnergyPlus" in a product name without the U.S. DOE's prior written consent. `DiGi.EnergyPlus` is an interface library that ships no EnergyPlus code, which reads as a reference to the software rather than a product name. Before any commercial release or package publication, confirm this reading or rename the repository.
