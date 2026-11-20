# Wake word: "hai sora" / "hey sora"

Training runs in Colab (GPU); nothing here runs in CI. Config: `hai_sora.yaml`.

## Colab

1. Upload `train_colab.ipynb` (this folder) to [Colab](https://colab.research.google.com/) and pick
   a T4 runtime. Runtime → Run all. It builds its own Python 3.11 venv (Colab's 3.13 has no
   `piper-phonemize-cross`/`torchvision==0.20.0` wheel) and the config is embedded, so nothing else
   is uploaded; ~4-8 h on a free T4, every cell resumable.
2. Download `/content/hai_sora.onnx` from the file browser; the last cell prints
   `SELESAI: /content/hai_sora.onnx`. No `.tflite` is produced.

The old "open the Drive notebook" steps are gone: that install cell now fails on Python 3.13.

## Accents

`train.py` passes no `model=` to `generate_samples()`, so voices cannot come from this YAML.
Shipped `.pt` voices are en_US only (`en_US-libritts_r-medium`, 904 LibriTTS speakers), plus
de/fr/nl medium. **No en_GB, id_ID, es_ES, pt_BR or hi_IN `.pt` exists** (those are ONNX-only
in `rhasspy/piper-voices`, which `generate_samples()` cannot load). To cover them, render clips
with the `piper` CLI, resample to 16 kHz mono int16, and drop them into
`hai_sora_model/hai_sora/positive_train/` before `--generate_clips` (it skips generation once
the folder has >=95% of `n_samples`). Record 10 real clips per accent too: they are the test set.

## Acceptance, per accent

`python score_wavs.py hai_sora.onnx clips/<accent>/` with 10 real clips per accent
(16 kHz mono, `melspectrogram.onnx` + `embedding_model.onnx` beside the classifier).
Pass = >=9/10 clips score >= 0.5 **and** < 0.5 false activations/hour on the device.
