"""Converts OpenCV's SFace (ONNX) to Core ML and checks both give the same answers.

Only needed to rebuild Models/SFace.mlpackage. From Tools/:
  1. python3.12 -m venv venv && ./venv/bin/pip install -r requirements.txt
  2. Download face_recognition_sface_2021dec.onnx from github.com/opencv/opencv_zoo to work/sface.onnx
     SHA-256: 0ba9fbfa01b5270c96627c4ef784da859931e02f04419c829e83484087c34e79
  3. ./venv/bin/python convert_sface.py

Input: 112x112 RGB face image, values 0-255 (the model normalizes internally).
Output: "embedding", 128 numbers. Compare two of them with cosine similarity.
"""
import coremltools as ct
import numpy as np
import onnx
import onnxruntime as ort
import torch
from onnx2torch import convert
from PIL import Image, ImageFilter

SOURCE = "work/sface.onnx"
TARGET = "../Models/SFace.mlpackage"

net = convert(onnx.load(SOURCE)).eval()
example = torch.rand(1, 3, 112, 112) * 255
with torch.no_grad():
    traced = torch.jit.trace(net, example)

model = ct.convert(
    traced,
    inputs=[ct.ImageType(name="face", shape=(1, 3, 112, 112), color_layout=ct.colorlayout.RGB)],
    outputs=[ct.TensorType(name="embedding")],
    minimum_deployment_target=ct.target.macOS14,
    convert_to="mlprogram",
)
model.author = "OpenCV Zoo (SFace), converted for FacePeek"
model.license = "Apache License 2.0"
model.short_description = "Turns an aligned 112x112 face into a 128-number embedding."
model.save(TARGET)

original = ort.InferenceSession(SOURCE, providers=["CPUExecutionProvider"])
rng = np.random.default_rng(0)
worst = 1.0
for i in range(20):
    noise = Image.fromarray(rng.integers(0, 256, (112, 112, 3), dtype=np.uint8))
    image = noise.filter(ImageFilter.GaussianBlur(i % 8))
    pixels = np.asarray(image, dtype=np.float32).transpose(2, 0, 1)[None]
    a = original.run(None, {"data": pixels})[0].ravel()
    b = model.predict({"face": image})["embedding"].ravel()
    worst = min(worst, float(a @ b / np.linalg.norm(a) / np.linalg.norm(b)))
print(f"Worst match with the original over 20 images: {worst:.6f} (1 = identical)")
assert worst > 0.999, "Core ML model does not match the original"
