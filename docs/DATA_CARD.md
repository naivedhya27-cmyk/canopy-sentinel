# Data card

Every item is a real public record: bird and animal sound recordings, wildlife photos and camera-trap frames, with environmental noise for the noise tests. Nothing is simulated. This card is written by R/cs_docs.R from the item table (data/items/items.csv) and the species plan (data/meta/species_plan.csv); the rules behind it are in docs/ANALYSIS_PLAN version 9.0.md, sections 1 and 2.

## Sources

| Source | Items | Used (not left out) | Most common licences (items) | Where |
|---|---|---|---|---|
| Xeno-canto bird sound recordings (through GBIF) | 5,895 | 5,894 | CC BY-NC-SA 4.0 (5,339), CC BY-NC-SA 3.0 (365), CC BY-SA 4.0 (112), CC0 1.0 (48), and 3 more | https://xeno-canto.org, records read through https://www.gbif.org |
| iNaturalist research-grade observations | 4,858 | 4,849 | CC BY-NC (4,124), CC BY (568), CC0 (166) | https://www.inaturalist.org |
| ESC-50 environmental sounds | 1,244 | 1,065 | ESC-50 itself: CC BY-NC 3.0; its source clips: CC BY (599), CC0 (506), CC BY-NC (114), CC Sampling+ (25) | https://github.com/karolpiczak/ESC-50 |
| LILA ENA24-detection camera-trap images | 3,597 | 3,597 | CDLA-Permissive-1.0 (3,597) | https://lila.science/datasets/ena24detection |
| LILA Snapshot Kruger, season 1 | 940 | 940 | CDLA-Permissive-1.0 (940) | https://lila.science/datasets/snapshot-kruger |

Each item keeps its own licence, rights holder and page link in the item table, and the app shows them beside every observation. No item carries a no-derivatives licence term. The other 756 ESC-50 clips belong to categories outside the roles below and are not used.

## Roles

- known: one of the 40 known species, or one of the 56 camera-trap classes in the table further down.
- heldout: one of the 12 held-out species or 8 held-out camera-trap classes. They never enter training, validation, calibration or any threshold, and are read once, in the test reading.
- unlabelled: the unlabelled pool. Its names are hidden from every model.
- noise and unfamiliar_bio: ESC-50 environmental noise, and ESC-50 animals that are none of the known species.
- possibly_known: ESC-50 crow and chirping-bird clips, which may hold a known species; they are scored apart and never counted as unfamiliar.
- empty and false_trigger: camera frames with no animal (Kruger), and frames triggered by a vehicle (ENA24).
- excluded: left out, with the reason further down.

| Role | Xeno-canto | iNaturalist | ESC-50 | ENA24 | Kruger | Total |
|---|---|---|---|---|---|---|
| empty | 0 | 0 | 0 | 0 | 420 | 420 |
| excluded | 1 | 9 | 179 | 0 | 0 | 189 |
| false_trigger | 0 | 0 | 0 | 137 | 0 | 137 |
| heldout | 540 | 1,040 | 0 | 510 | 133 | 2,223 |
| known | 3,545 | 3,701 | 0 | 2,950 | 387 | 10,583 |
| noise | 0 | 0 | 684 | 0 | 0 | 684 |
| possibly_known | 0 | 0 | 71 | 0 | 0 | 71 |
| unfamiliar_bio | 0 | 0 | 310 | 0 | 0 | 310 |
| unlabelled | 1,809 | 108 | 0 | 0 | 0 | 1,917 |

## Splits

No recordist, observer or camera-site group sits in two splits (R/cs_tests.R checks it): each group's split comes from the MD5 hash of its name, train below 0.50, validation 0.50 to 0.60, calibration 0.60 to 0.80, test 0.80 and above. ESC-50 keeps its own five folds: folds 1 and 2 train, 3 validation, 4 calibration, 5 test. Held-out items have a split of their own.

| Role | Train | Validation | Calibration | Test | Held out |
|---|---|---|---|---|---|
| empty | 332 | 2 | 72 | 14 | 0 |
| false_trigger | 71 | 11 | 21 | 34 | 0 |
| heldout | 0 | 0 | 0 | 0 | 2,223 |
| known | 5,385 | 911 | 2,092 | 2,195 | 0 |
| noise | 271 | 135 | 139 | 139 | 0 |
| possibly_known | 30 | 13 | 13 | 15 | 0 |
| unfamiliar_bio | 122 | 66 | 63 | 59 | 0 |
| unlabelled | 741 | 137 | 561 | 478 | 0 |

## Known species

14 of the 40 known species are Western Ghats birds; the other 26 come from Africa, Asia, Europe, North America, Oceania and South America (data/meta/species_plan.csv). No known item was recorded or photographed inside the Western Ghats strip: the models learn every known species from records made elsewhere, and the strip's own records are the unlabelled local case.

| Species | Common name | Group | Region | Sound items | Photos |
|---|---|---|---|---|---|
| *Cisticola chiniana* | Rattling Cisticola | Aves | Africa | 122 | 32 |
| *Laniarius ferrugineus* | Southern Boubou | Aves | Africa | 113 | 28 |
| *Pycnonotus barbatus* | Common Bulbul | Aves | Africa | 129 | 39 |
| *Telophorus zeylonus* | Bokmakierie | Aves | Africa | 108 | 18 |
| *Corvus macrorhynchos* | Large-billed Crow | Aves | Asia | 139 | 52 |
| *Hypsipetes leucocephalus* | Black Bulbul | Aves | Asia | 144 | 55 |
| *Pycnonotus sinensis* | Light-vented Bulbul | Aves | Asia | 145 | 55 |
| *Corvus corax* | Common Raven | Aves | Europe | 145 | 55 |
| *Passer domesticus* | House Sparrow | Aves | Europe | 145 | 55 |
| *Phylloscopus collybita* | Common Chiffchaff | Aves | Europe | 145 | 55 |
| *Sturnus vulgaris* | European Starling | Aves | Europe | 145 | 55 |
| *Turdus merula* | Eurasian Blackbird | Aves | Europe | 145 | 55 |
| *Agelaius phoeniceus* | Red-winged Blackbird | Aves | North America | 145 | 55 |
| *Cardinalis cardinalis* | Northern Cardinal | Aves | North America | 145 | 55 |
| *Corvus brachyrhynchos* | American Crow | Aves | North America | 145 | 55 |
| *Melospiza melodia* | Song Sparrow | Aves | North America | 145 | 55 |
| *Mimus polyglottos* | Northern Mockingbird | Aves | North America | 145 | 55 |
| *Turdus migratorius* | American Robin | Aves | North America | 145 | 55 |
| *Colluricincla harmonica* | Gray Shrikethrush | Aves | Oceania | 144 | 55 |
| *Cracticus torquatus* | Grey Butcherbird | Aves | Oceania | 128 | 55 |
| *Pachycephala pectoralis* | Golden Whistler | Aves | Oceania | 126 | 55 |
| *Prosthemadera novaeseelandiae* | Tūī | Aves | Oceania | 115 | 41 |
| *Myiopsitta monachus* | Monk Parakeet | Aves | South America | 145 | 55 |
| *Pitangus sulphuratus* | Great Kiskadee | Aves | South America | 144 | 55 |
| *Rupornis magnirostris* | Roadside Hawk | Aves | South America | 145 | 55 |
| *Tyrannus melancholicus* | Tropical Kingbird | Aves | South America | 145 | 55 |
| *Centropus sinensis* | Greater Coucal | Aves | Western Ghats | 115 | 28 |
| *Cinnyris asiaticus* | Purple Sunbird | Aves | Western Ghats | 116 | 25 |
| *Dendrocitta vagabunda* | Rufous Treepie | Aves | Western Ghats | 109 | 24 |
| *Dicrurus paradiseus* | Greater Racket-tailed Drongo | Aves | Western Ghats | 125 | 34 |
| *Eudynamys scolopaceus* | Asian Koel | Aves | Western Ghats | 145 | 53 |
| *Halcyon smyrnensis* | White-throated Kingfisher | Aves | Western Ghats | 121 | 36 |
| *Hypothymis azurea* | Black-naped Monarch | Aves | Western Ghats | 125 | 35 |
| *Orthotomus sutorius* | Common Tailorbird | Aves | Western Ghats | 143 | 51 |
| *Parus cinereus* | Asian Tit | Aves | Western Ghats | 144 | 54 |
| *Phylloscopus nitidus* | Green Warbler | Aves | Western Ghats | 123 | 32 |
| *Phylloscopus trochiloides* | Greenish Warbler | Aves | Western Ghats | 145 | 55 |
| *Psilopogon haemacephalus* | Coppersmith Barbet | Aves | Western Ghats | 118 | 28 |
| *Pycnonotus jocosus* | Red-whiskered Bulbul | Aves | Western Ghats | 140 | 52 |
| *Spilornis cheela* | Crested Serpent-Eagle | Aves | Western Ghats | 131 | 42 |

## Camera-trap classes

Frames per class in the known role. Besides these, 420 Kruger frames hold no animal and 137 ENA24 frames were triggered by a vehicle.

| Class | Set | Frames |
|---|---|---|
| Bird | ENA24 | 170 |
| Eastern Gray Squirrel | ENA24 | 170 |
| Eastern Chipmunk | ENA24 | 170 |
| Woodchuck | ENA24 | 170 |
| Wild Turkey | ENA24 | 170 |
| White_Tailed_Deer | ENA24 | 170 |
| Virginia Opossum | ENA24 | 170 |
| Eastern Cottontail | ENA24 | 170 |
| Striped Skunk | ENA24 | 170 |
| Eastern Fox Squirrel | ENA24 | 170 |
| Northern Raccoon | ENA24 | 170 |
| Grey Fox | ENA24 | 170 |
| Dog | ENA24 | 170 |
| American Crow | ENA24 | 170 |
| Chicken | ENA24 | 170 |
| Coyote | ENA24 | 170 |
| Bobcat | ENA24 | 170 |
| Horse | ENA24 | 60 |
| warthog | Kruger | 33 |
| impala | Kruger | 32 |
| hare | Kruger | 32 |
| buffalo | Kruger | 31 |
| zebraburchells | Kruger | 30 |
| steenbok | Kruger | 29 |
| hyenaspotted | Kruger | 28 |
| giraffe | Kruger | 27 |
| waterbuck | Kruger | 23 |
| birdother | Kruger | 21 |
| dikdik | Kruger | 14 |
| civet | Kruger | 11 |
| porcupine | Kruger | 8 |
| harespring | Kruger | 7 |
| lionfemale | Kruger | 7 |
| duikercommongrey | Kruger | 7 |
| rabbitredrock | Kruger | 6 |
| nyala | Kruger | 6 |
| leopard | Kruger | 5 |
| jackalsidestriped | Kruger | 4 |
| wilddog | Kruger | 3 |
| serval | Kruger | 3 |
| caracal | Kruger | 2 |
| jackalblackbacked | Kruger | 2 |
| genetcommonsmallspotted | Kruger | 2 |
| birdsofprey | Kruger | 2 |
| foxbateared | Kruger | 1 |
| oribi | Kruger | 1 |
| wildcat | Kruger | 1 |
| rhinoceros | Kruger | 1 |
| klipspringer | Kruger | 1 |
| aardvarkantbear | Kruger | 1 |
| roan | Kruger | 1 |
| monkeyvervet | Kruger | 1 |
| cheetah | Kruger | 1 |
| duikerrednatal | Kruger | 1 |
| aardwolf | Kruger | 1 |
| reedbuck | Kruger | 1 |

## Held-out species and camera-trap classes

The 12 held-out species (never trained on): *Andropadus importunus* (Sombre Greenbul), *Tadorna ferruginea* (Ruddy Shelduck), *Erithacus rubecula* (European Robin), *Turdus philomelos* (Song Thrush), *Dumetella carolinensis* (Gray Catbird), *Quiscalus quiscula* (Common Grackle), *Dicrurus bracteatus* (Spangled Drongo), *Dendrocygna autumnalis* (Black-bellied Whistling-Duck), *Acrocephalus dumetorum* (Blyth's Reed Warbler), *Dicrurus macrocercus* (Black Drongo), *Pycnonotus cafer* (Red-vented Bulbul) and *Vanellus indicus* (Red-wattled Lapwing).

The 8 held-out camera-trap classes: American Black Bear (ENA24), Domestic Cat (ENA24), Red Fox (ENA24), wildebeestblue (Kruger), kudu (Kruger), baboon (Kruger), hippopotamus (Kruger) and elephant (Kruger).

## Unlabelled pool

| Source | Part | Items |
|---|---|---|
| Xeno-canto | inside the Western Ghats strip | 1,809 |
| iNaturalist | inside the Western Ghats strip | 108 |

Its names are hidden from every model. They are read only on validation items, to pick the novelty score and to check the review queue; on calibration items, to fit the review queue's target; and to score the clusters. The wider South Asian part that the plan adds from its own list (section 1.2, data/meta/xc_more_get.csv) is not in it: that list was never fetched, so the pool is the strip alone, and the validation stand-ins all come from inside the strip.

## Left out, and why

| Reason | Items |
|---|---|
| digital silence in 5% or more of frames | 170 |
| the same file content as an item kept (the Xeno-canto copy is kept first) | 10 |
| source recording in two ESC-50 folds | 9 |
| the file could not be fetched (the row stays in the table and is never read) | 3 |

## People

Recordists, observers and photographers appear only as each record's rights holder (3,765 distinct names), for credit and to keep each person's records in one split. iNaturalist points the observer chose to obscure are used as given and flagged (349 items). Beyond each record's own place, date and page link, nothing about any person is kept.

