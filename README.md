# MeowID

A small, pastel pink macOS menu bar app that hides chosen apps until it recognizes your face. With pixel cats.

<p align="center">
  <a href="https://kamolchanok-saengtong.github.io/MeowID/"><img src="docs/meowid.gif" width="576" alt="Pixel animation: MeowID hides Notes, finds a face, straightens it, turns it into 128 numbers, compares them, waits for a blink, then opens Notes"></a>
</p>
<p align="center">
  <a href="https://kamolchanok-saengtong.github.io/MeowID/"><img src="docs/play.png" width="308" alt="Play with the MeowID cat"></a>
</p>

Click the picture to try it: choose who is at the camera, make the cat stricter, blink, and see the code behind each step. It runs in your browser and never uses your camera.

- Locks Notes by default; Photos, Messages and Notion are optional
- Learns your face from 7 angles and asks for a blink
- Touch ID is always the backup
- Works on your Mac only: no camera pictures are saved and nothing is sent anywhere. The face numbers are kept in an encrypted file, with the key in your Keychain

**This is a fun project, not real security.** It hides apps but does not encrypt what is in them, and a video of you may fool it. It does not change the Mac login.

## Build

Needs macOS 14 or later and Xcode.

```
./build.sh     # builds and opens dist/MeowID.app
swift test     # runs the tests
```

The app is signed ad hoc, so you have to teach it your face again after every rebuild.

## Face model

`Models/SFace.mlpackage` is the SFace face recognition model from [OpenCV Zoo](https://github.com/opencv/opencv_zoo), licensed under the [Apache License 2.0](Models/SFace-LICENSE.txt). It was changed from ONNX to Core ML format with `Tools/convert_sface.py`.
