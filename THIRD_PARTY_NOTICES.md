# Target Note 2 component notices

The [proprietary license](LICENSE) applies to the original Target Note 2 work.
The following components retain their upstream licenses.

- Flutter and its platform integration files are covered by the [Flutter license](licenses/Flutter.txt). Flutter generates the dependency notices in the application assets. See [pubspec.lock](https://github.com/targetmathematics01/target-note-2/blob/main/pubspec.lock) for the Dart dependency versions.
- The bundled Pyidaungsu faces are copyright MCF, 2014 and 2016. The bundled Noto Sans Myanmar faces are copyright Google Inc., 2015. Both use the SIL Open Font License 1.1. See [Pyidaungsu](licenses/Pyidaungsu-OFL.txt) and [Noto Sans Myanmar](licenses/NotoSansMyanmar-OFL.txt).
- Page OCR code and the adapted eraser algorithm are covered by the [Page OCR MIT license](licenses/Page-OCR-MIT.txt). The desktop packages include selected components of the Page OCR runtime with their own notices. The Windows runtime also uses [llama.cpp](licenses/llama.cpp-LICENSE.txt). The macOS distribution adds an optional external formula model lookup.
- The [Surya OCR 2 weights](https://huggingface.co/datalab-to/surya-ocr-2) and their derivatives have [separate usage and output terms](MODEL-TERMS.md). The Myanmar conversions by pndaza are [MLX](https://huggingface.co/pndaza/surya-ocr-burmese-8bit-MLX) and [GGUF](https://huggingface.co/pndaza/surya-ocr-burmese-8bit-GGUF). The [Burmese handwriting adapter notice](licenses/Burmese-Handwriting-NOTICE.txt) identifies the data and changes. The model files are supplied with desktop releases, outside the source tree.
- The equation recognition components include [UniMERNet](licenses/LICENSE-UniMERNet-Apache-2.0.txt) and, on macOS, [PP-FormulaNet](licenses/PP-FormulaNet-LICENSE.txt). Optional [GLM-OCR](https://huggingface.co/zai-org/GLM-OCR) weights use the [MLX community conversion](https://huggingface.co/mlx-community/GLM-OCR-4bit).
- The Python runtimes ship their own package metadata and notices. See the runtime folders for the license texts covering Python, PDFium, ONNX Runtime and the other bundled components. The Android app does not bundle desktop OCR weights.

## Android offline text

[Tesseract4Android 4.8.0](https://github.com/adaptech-cz/Tesseract4Android/tree/4.8.0) includes the Tesseract and Leptonica Android bindings. See the [Apache 2.0 license](licenses/Tesseract4Android-Apache-2.0.txt). The unmodified English and Myanmar [tessdata_fast](https://github.com/tesseract-ocr/tessdata_fast) models have their own [Apache 2.0 license](licenses/tessdata-fast-Apache-2.0.txt). The native library also uses Leptonica, libjpeg and libpng. See the accompanying notices.

This software is based in part on the work of the Independent JPEG Group.
