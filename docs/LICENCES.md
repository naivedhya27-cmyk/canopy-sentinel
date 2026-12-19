# Licences

Every item keeps its own licence, rights holder and source page. This page lists each licence in use, how many items carry it, where its whole text is kept in this repository and how the app meets its terms. It is written by R/cs_docs.R licences from the item table and the app bundle.

## The licences in use

| Licence | Items, by source | Shown in the app | Whole text |
|---|---|---|---|
| [CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/) | Xeno-canto 5,339 | 5,335 | licences/licenses_by-nc-sa_4.0.txt |
| [CDLA-Permissive-1.0](https://cdla.dev/permissive-1-0/) | ENA24 3,597, Kruger 940 | 4,537 | licences/permissive-1-0.txt |
| [CC BY-NC 4.0](https://creativecommons.org/licenses/by-nc/4.0/) | Xeno-canto 12, iNaturalist 4,124 | 2,748 | licences/licenses_by-nc_4.0.txt |
| [CC BY-NC 3.0](https://creativecommons.org/licenses/by-nc/3.0/) | ESC-50 1,244, ESC-50 source clips 114 | 1,065 | licences/licenses_by-nc_3.0.txt |
| [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) | Xeno-canto 48, iNaturalist 166, ESC-50 source clips 506 | 155 | licences/publicdomain_zero_1.0.txt |
| [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/) | ESC-50 source clips 599 | 0 | licences/licenses_by_3.0.txt |
| [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) | Xeno-canto 10, iNaturalist 568 | 375 | licences/licenses_by_4.0.txt |
| [CC BY-NC-SA 3.0](https://creativecommons.org/licenses/by-nc-sa/3.0/) | Xeno-canto 365 | 365 | licences/licenses_by-nc-sa_3.0.txt |
| [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) | Xeno-canto 112 | 111 | licences/licenses_by-sa_4.0.txt |
| [CC Sampling+ 1.0](https://creativecommons.org/licenses/sampling+/1.0/) | ESC-50 source clips 25 | 0 | licences/licenses_sampling+_1.0.txt |
| [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/) | Xeno-canto 9 | 9 | licences/licenses_by-sa_3.0.txt |

## How the terms are met

- Credit: beside every recording, photo and camera-trap frame the app shows the rights holder, a link to the licence and a link to the source record. 14,700 of the 14,700 observations in the app bundle carry all three.
- Changes marked: the app says beside each one that a clip is cut from the original recording, a spectrogram drawn from the clip, or a picture resized from the original (CC 4.0 section 3(a)(1)(B)), and the media folder carries a NOTICE.txt that says the same (CDLA-Permissive 1.0 section 3.1(b)).
- Non-commercial: Canopy Sentinel is non-commercial research; the app sells nothing and carries no advertising, as the NC licences ask. A paid service would first be retrained without the NC items, or their rights holders asked.
- ShareAlike: the clips and pictures the app shares are offered under their own licence, named and linked beside them. The MIT licence in LICENSE covers the code alone.
- No derivatives: no item carries a no-derivatives term, and the item test refuses one.
- CDLA-Permissive 1.0 (the LILA camera traps): its text is kept here and linked beside every frame, and the data provider's credit is kept (section 3.1(a) and (c)).
- iNaturalist's short codes (cc-by-nc and the others) are the 4.0 licences: iNaturalist's own records on GBIF link each photo to the 4.0 licence (https://api.gbif.org/v1/occurrence/search?datasetKey=50c9509d-22c7-4a22-a47d-8c48425ef4a7&mediaType=StillImage&limit=3).
- ESC-50 (2015) is CC BY-NC 3.0 as a whole and names each clip's Freesound licence without a version (CC-BY, CC-BY-NC, CC0, CC-Sampling+). Freesound offered the 3.0 licences until 4 April 2022, when uploaders could first move their sounds to 4.0 (https://blog.freesound.org/?p=1418), so each clip's licence is read as CC BY 3.0, CC BY-NC 3.0, CC0 1.0 or Sampling+ 1.0, as Freesound's own pages show (sound 110389 CC BY 3.0, 40730 Sampling+ 1.0, 100032 CC0 1.0). Sound 16568, CC BY-NC when ESC-50 cut it, now shows CC BY-NC 4.0: a licence once given is not withdrawn, and the use here meets the terms of both versions. Each clip's own licence is named beside it, and its text is kept here too.

## GBIF

GBIF's data user agreement (last updated 15 September 2026) is kept whole in licences/gbif_data_user_agreement.txt. What it asks, and how it is met:

- The owner's identifier stays with every record shared onward (provision 2): each observation keeps its rights holder and its source page, in the app and in app/data/obs.csv.
- The data publishers are cited, with each dataset's DOI (provision 3):
  - The Xeno-canto records and the trend counts: Vellinga W P, Planqué B, Vellinga W (2026). Xeno-canto - Bird sounds from around the world. Xeno-canto Foundation for Nature Sounds. Occurrence dataset https://doi.org/10.15468/qv0ksn accessed via GBIF.org on 2026-12-19.
  - The species keys: GBIF Secretariat (2023). GBIF Backbone Taxonomy. Checklist dataset https://doi.org/10.15468/39omei accessed via GBIF.org on 2026-12-19.
- Each publisher's licence is followed (provision 4): the sections above.
- The API is used within GBIF's technical rules and never so as to disrupt it (provision 7): the trend view asks for counts only (facets, no record pulled), keeps every answer so no question is asked twice, waits 0.15 s between calls and backs off before a retry.
- The Xeno-canto records and the trend counts were read through the occurrence search API, which gives no download DOI. GBIF's citation guide asks that each data publisher be acknowledged, and Xeno-canto is the only one, cited above; a derived dataset with a DOI of its own needs a GBIF.org account and has not been made.
- Provisions 5 (digital sequence information) and 6 (registration) do not apply: no sequence data is used and no account was made.

## Climate layers and pretrained networks

- WorldClim 2.1, the climate and elevation layers behind the habitat model (licences/worldclim_licence.txt): free for academic and other non-commercial use; redistribution or commercial use needs prior permission. The rasters stay on the machine that runs the pipeline. The repository and the app carry only the habitat forest and its output on a land grid, which hold no climate value, and nothing is sold.
- ResNet-18 with ImageNet weights, through torchvision (BSD-3-Clause, licences/model_torchvision_bsd3.txt): the sound network in app/models is trained on from it, so app/models/NOTICE.txt carries torchvision's copyright notice, conditions and disclaimer, as clause 2 asks of a redistribution in binary form. The name of the copyright holder is used for no endorsement (clause 3).
- ConvNeXt-Tiny with ImageNet-22k weights (MIT, licences/model_convnext_mit.txt) and RF-DETR base with COCO weights (Apache-2.0, licences/model_rfdetr_apache2.txt): used as published and fetched by the torchvision package when the app starts. The repository carries only this project's heads on top of them, and CREDITS.md names both.

