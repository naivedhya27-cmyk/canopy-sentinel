# Threatened species: how their locations are protected

Written by `R/cs_protect.R apply` on 20 Dec 2026, 15:16. The method follows GBIF's guidance, read whole: Chapman AD (2020) Current Best Practices for Generalizing Sensitive Species Occurrence Data, version 1.2. Copenhagen: GBIF Secretariat. https://doi.org/10.15468/doc-5jp4-5g10.

## What is done

- Every species name in the app (the recorded name, the name the networks gave and the game's answer) is looked up in the GBIF backbone, and its global IUCN Red List category is read from the GBIF species API. The look-ups are kept in the private data folder and read again after 30 days.
- A record whose recorded, predicted or answer species is Critically Endangered, Endangered or Vulnerable is treated as sensitive. The Red List category is the trigger: the guidance asks for a case-by-case decision on top of a trigger list, and none was made here, so every threatened species is protected by precaution.
- Its coordinates are rounded on a decimal geographic grid, as the guidance recommends over random offsets: 0.1 degree for Endangered and Vulnerable species (the guidance's category 2) and 1 degree for Critically Endangered ones (category 1). Where 0.1 degree of longitude is narrower than 10 km, away from the tropics, the longitude step is widened (0.2, 0.5 or 1 degree) so that every cell is at least 10 km across both ways. This is the one place the method goes past the guidance.
- Each such record carries the guidance's record-level metadata in Darwin Core terms: sensitive, dataGeneralizations, informationWithheld, coordinateUncertaintyInMeters, precisionDataProvided, precisionDataStored, dataSensitiveReason and sensitiveDateForReview (the review date is two years on).
- Only the public copy is changed. The coordinates as received stay unaltered in the private data folder, as the guidance asks. The date, the observer's name and the source page stay with every record: the licences ask for the credit, and the guidance advises against hiding related fields.
- The map, the downloads, the app's files in the repository and the live app all read the same generalised file. `R/cs_protect.R check` reads them back, the live map included.

## The species

54 records of 10 threatened species were generalised.

| Species | Red List | Records | Latitude step (degree) | Longitude step (degree) |
|---|---|---|---|---|
| Heteroglaux blewitti | Endangered | 21 | 0.1 | 0.1 |
| Charadrius mongolus | Endangered | 1 | 0.1 | 0.1 |
| Ocyceros griseus | Vulnerable | 17 | 0.1 | 0.1 |
| Anthus nilghiriensis | Vulnerable | 3 | 0.1 | 0.1 |
| Sterna aurantia | Vulnerable | 3 | 0.1 | 0.1 |
| Halcyon pileata | Vulnerable | 3 | 0.1 | 0.1 |
| Buceros bicornis | Vulnerable | 2 | 0.1 | 0.1 |
| Ficedula subrubra | Vulnerable | 2 | 0.1 | 0.1 |
| Montecincla meridionalis | Vulnerable | 1 | 0.1 | 0.1 |
| Chaetornis striata | Vulnerable | 1 | 0.1 | 0.1 |

The same table is in docs/THREATENED_SPECIES.csv.
