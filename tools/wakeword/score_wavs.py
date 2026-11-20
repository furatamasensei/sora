#!/usr/bin/env python3
"""Print the max openWakeWord score for every WAV in a folder (acceptance test).

    python score_wavs.py hai_sora.onnx clips/hi_IN/ [--threshold 0.5]

Needs `melspectrogram.onnx` + `embedding_model.onnx` next to the classifier (or in the
current directory); grab them from an openWakeWord release, e.g.
https://github.com/dscripka/openWakeWord/releases/download/v0.5.1/melspectrogram.onnx
"""
import argparse
import pathlib
import sys

import numpy as np
import onnxruntime as ort
from scipy.io import wavfile

SR = 16000
MEL_FRAMES = 76  # mel frames per embedding window
MEL_HOP = 8
CTX = 16  # embedding frames per classifier input


def read_wav(path):
    sr, x = wavfile.read(path)
    if sr != SR:
        sys.exit(f"{path}: {sr} Hz -- resample to 16 kHz mono first")
    if x.ndim > 1:
        x = x[:, 0]
    if x.dtype.kind == "f":
        x = np.clip(x, -1, 1) * 32767
    return x.astype(np.int16)


class Scorer:
    def __init__(self, model, model_dir):
        self.clf = ort.InferenceSession(str(model), providers=["CPUExecutionProvider"])
        self.clf_input = self.clf.get_inputs()[0].name
        self.mel = ort.InferenceSession(str(model_dir / "melspectrogram.onnx"),
                                        providers=["CPUExecutionProvider"])
        self.emb = ort.InferenceSession(str(model_dir / "embedding_model.onnx"),
                                        providers=["CPUExecutionProvider"])

    def score(self, audio):
        # 1 s of silence on each side so the phrase sits fully inside a classifier window
        audio = np.concatenate([np.zeros(SR, np.int16), audio, np.zeros(SR, np.int16)])
        spec = self.mel.run(None, {"input": audio[None].astype(np.float32)})[0].squeeze()
        spec = spec / 10 + 2  # same transform openWakeWord applies
        windows = [spec[i:i + MEL_FRAMES]
                   for i in range(0, len(spec) - MEL_FRAMES + 1, MEL_HOP)]
        emb = self.emb.run(None, {"input_1": np.array(windows)[..., None].astype(np.float32)})[0]
        frames = emb.reshape(-1, emb.shape[-1])
        if len(frames) < CTX:
            sys.exit("clip too short: need >= ~2 s of audio")
        ctx = [frames[i:i + CTX] for i in range(len(frames) - CTX + 1)]
        # shortcut: one max over the whole clip, no streaming/debounce like the runtime uses;
        # fine for ranking clips, not for measuring live false-activation rate.
        return float(np.max(self.clf.run(None, {self.clf_input: np.array(ctx, np.float32)})[0]))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("model")
    ap.add_argument("folder")
    ap.add_argument("--threshold", type=float, default=0.5)
    args = ap.parse_args()

    model = pathlib.Path(args.model)
    model_dir = next((d for d in (model.parent, pathlib.Path("."))
                      if (d / "melspectrogram.onnx").exists()), None)
    if model_dir is None:
        sys.exit("melspectrogram.onnx / embedding_model.onnx not found next to the model or in .")

    scorer = Scorer(model, model_dir)
    wavs = sorted(pathlib.Path(args.folder).glob("*.wav"))
    if not wavs:
        sys.exit(f"no .wav in {args.folder}")

    hits = 0
    for wav in wavs:
        score = scorer.score(read_wav(wav))
        hits += score >= args.threshold
        print(f"{score:.4f}  {wav.name}")
    print(f">= {args.threshold}: {hits}/{len(wavs)}")


if __name__ == "__main__":
    main()
