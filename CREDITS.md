# Credits

Canopy Sentinel stands on open data, open models and open software. Thank you to everyone below. This file is written by R/cs_docs.R from the item table and the code itself.

## Data

- Xeno-canto bird sound recordings (through GBIF) (https://xeno-canto.org, records read through https://www.gbif.org): 5,895 items from 1,057 rights holders. Licences: CC BY-NC-SA 4.0 (5,339), CC BY-NC-SA 3.0 (365), CC BY-SA 4.0 (112), CC0 1.0 (48), CC BY-NC 4.0 (12), CC BY 4.0 (10) and CC BY-SA 3.0 (9).
- iNaturalist research-grade observations (https://www.inaturalist.org): 4,858 items from 2,242 rights holders. Licences: CC BY-NC (4,124), CC BY (568) and CC0 (166).
- ESC-50 environmental sounds (https://github.com/karolpiczak/ESC-50): 1,244 items from 464 rights holders. Licences: the set itself CC BY-NC 3.0, its source clips CC BY (599), CC0 (506), CC BY-NC (114) and CC Sampling+ (25).
- LILA ENA24-detection camera-trap images (https://lila.science/datasets/ena24detection): 3,597 items from rights holder Yousif, Kays and He, University of Missouri (ENA24-detection, LILA). Licences: CDLA-Permissive-1.0 (3,597).
- LILA Snapshot Kruger, season 1 (https://lila.science/datasets/snapshot-kruger): 940 items from rights holder Snapshot Safari, Snapshot Kruger season 1 (LILA). Licences: CDLA-Permissive-1.0 (940).
- WorldClim 2.1 climate and elevation layers (https://www.worldclim.org): free for academic and other non-commercial use; redistribution or commercial use is not allowed without prior permission. The rasters stay out of this repository and the app, which carry only values derived from them.
- GBIF (https://www.gbif.org): the GBIF Backbone Taxonomy for species keys, the Xeno-canto records and the occurrence counts behind the trend view. Cited as GBIF asks:
  - Vellinga W P, Planqué B, Vellinga W (2026). Xeno-canto - Bird sounds from around the world. Xeno-canto Foundation for Nature Sounds. Occurrence dataset https://doi.org/10.15468/qv0ksn accessed via GBIF.org on 2026-12-19.
  - GBIF Secretariat (2023). GBIF Backbone Taxonomy. Checklist dataset https://doi.org/10.15468/39omei accessed via GBIF.org on 2026-12-19.

## Pretrained networks

Loaded through the torchvision package for R:

- ResNet-18 with ImageNet weights (model_resnet18): the start of the sound network, which this project trains further on its own recordings, first without labels and then with them.
- ConvNeXt-Tiny with ImageNet-22k weights (model_convnext_tiny_22k): the picture network.
- RF-DETR base with COCO weights (model_rfdetr_base): the animal finder for camera frames and photos.

## Software

R 4.6.1, with these packages:

| Package | Version |
|---|---|
| aricode | 1.1.0 |
| av | 0.9.6 |
| bslib | 0.10.0 |
| chromote | 0.5.1 |
| data.table | 1.18.6.1 |
| dbscan | 1.2.4 |
| digest | 0.6.39 |
| htmltools | 0.5.9 |
| httr2 | 1.3.0 |
| jpeg | 0.1.11 |
| jsonlite | 2.0.0 |
| leaflet | 2.2.3 |
| magick | 2.9.1 |
| plotly | 4.12.0 |
| ranger | 0.18.0 |
| rvest | 1.0.5 |
| seewave | 2.2.4 |
| sf | 1.1.0 |
| shiny | 1.13.0 |
| signal | 1.8.1 |
| terra | 1.9.11 |
| torch | 0.17.0 |
| torchvision | 0.10.0 |
| tuneR | 1.4.7 |
| uwot | 0.2.4 |
| xgboost | 3.2.1.1 |
| xml2 | 1.6.0 |

## Licence

The code is under the MIT licence (LICENSE). The data keep the licences listed above, and the pretrained weights the terms their publishers set.
