# Glance resource measurements

Measured on one Apple silicon Mac (24 GiB, 12 logical CPUs). Compare the release build of upstream commit `3a83786` with this branch in Eco mode. These figures describe a short synthetic clip. They do not predict battery life or peak memory during long calls.

| Processing path | Upstream CPU seconds | Eco CPU seconds | Upstream peak MiB | Eco peak MiB |
| --- | ---: | ---: | ---: | ---: |
| English speech recognition | 2.30 | 0.88 | 138 | 125 |
| English recognition and Hebrew translation | 3.83 | 2.26 | 299 | 287 |

CPU time is user plus system time across threads. In the speech-only test it fell by 62%. Eco changes the frequency and search width of draft decoding. On fast speech some words differed, even after commitment. Both builds passed the smoke tests. These are functional checks, not an accuracy evaluation.

An idle GUI launch of the new build measured 18.5 MiB physical footprint with no models loaded and 0.0% sampled CPU over three seconds. A temporary bundle identifier allowed this measurement while a release copy remained installed. The command-line tests above omit the GUI. The roughly 162 MiB difference between the Eco peaks shows the extra cost of the translation path on this clip, including temporary buffers. These are whole-process peaks, not exact allocations attributable to weights.

Ollama was off throughout. No general-purpose LLM runs for live captions or translation. For optional cleanup, measure the Ollama server and runner separately while inserting. Results depend on model size, context and server settings.

## Disk usage

The new app uses about 4.55 MiB before any downloads, compared with 10.84 MiB at the upstream commit. The new executable accounts for 3.4 MiB, including native inference code. The rest includes the icon, language catalog and licenses. Moving a model into a download saves total storage only for users who skip it.

| Component | MiB on disk |
| --- | ---: |
| App | 4.55 |
| Shared voice detector | 2.11 |
| English speech pack | 36.49 |
| Hebrew speech pack | 40.30 |
| Language detector for Auto | 4.24 |
| English to Hebrew translation | 79.68 |

English alone takes about 43 MiB in total. Enabling English to Hebrew translation brings that to about 123 MiB. Auto with both speech packs and the same translation takes about 167 MiB. These totals exclude build tools, test caches and optional Ollama models.

## Reproducing the comparison

Build upstream in a separate checkout and run `make test` on this branch. Use the same file and model directory for both executables. The sample was the 9.785-second Samantha fixture from `tests/smoke.sh`. These commands process it as quickly as possible with no live audio. Run each case three times and take the median CPU time and peak memory footprint from macOS time. Divide peak bytes by 1,048,576 for MiB.

```sh
export GLANCE_MODEL_DIR="$PWD/build/test-models"
app=build/Glance.app/Contents/MacOS/Glance
/usr/bin/time -l "$app" --smoke build/fast.wav en
/usr/bin/time -l "$app" --smoke build/fast.wav en he
```
