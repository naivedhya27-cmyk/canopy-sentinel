# Compute and energy

Every model in Canopy Sentinel was built on one laptop, and the live app runs on the same laptop's processor.

- Processor: Intel Core Ultra 9 275HX, 24 cores. Intel rates it at 55 W processor base power and 160 W maximum turbo power, the most it draws for longer than a second.
- Graphics card: NVIDIA GeForce RTX 5070 Ti Laptop GPU, with a power ceiling of 140 W as nvidia-smi reports it.

## Training

The sound network is trained on the graphics card (R/cs_ssl.R uses the card whenever torch finds one). The heads for sound, photos and camera frames are fitted on the processor with 2 threads.

| Run | Epochs | Minutes | Log |
|---|---|---|---|
| contrastive start (SimCLR) | 20 | 13.6 | logs/ssl_resnet18_s2026.csv |
| fine-tuning, seed 2026, the network the app uses | 30 | 8.72 | logs/tune_resnet18_ssl_s2026.csv |
| fine-tuning, seeds 2027 to 2030, the replication | 30 each | 9.03, 9.38, 10.37 and 11.57 | logs/tune_resnet18_ssl_s2027.csv to logs/tune_resnet18_ssl_s2030.csv |

The network the app uses took 22.32 minutes on the card, and all six runs together took 62.67 minutes. The card also extracted the picture features and ran the animal finder over the dataset; those passes are not counted here.

## Scoring

The live app scores a recording in a median of 0.877 s on 2 processor threads (docs/RESULTS.md, speed).

## Energy

Each figure is the time multiplied by the most power the hardware is rated or set to draw, so the real use is lower. They are upper bounds, not meter readings.

| What | Time | Power ceiling | Energy, at most |
|---|---|---|---|
| training the network the app uses | 22.32 min | 300 W: the card's 140 W and the processor's 160 W | 111.6 Wh (0.112 kWh) |
| all six training runs | 62.67 min | 300 W | 313.4 Wh (0.313 kWh) |
| scoring one recording | 0.877 s | 160 W: the whole processor, though the app uses 2 of its 24 cores | 140 J |
| scoring 10,000 recordings | 10,000 times 0.877 s | 160 W | 0.39 kWh |

The figures come from o37_energy.R, a script kept outside the app, which reads the hardware's own report and the logs above.

## Sources

- Intel, Intel Core Ultra 9 Processor 275HX, product specifications: https://www.intel.com/content/www/us/en/products/sku/242293/intel-core-ultra-9-processor-275hx-36m-cache-up-to-5-40-ghz/specifications.html
- NVIDIA System Management Interface (nvidia-smi), read on the build laptop.
