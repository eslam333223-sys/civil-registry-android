import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:image/image.dart' as img;
import 'package:onnxruntime/onnxruntime.dart';

class DetectedFaceItem {
  final int faceNum;
  final Uint8List cropPng;
  final Float32List embedding;
  DetectedFaceItem({required this.faceNum, required this.cropPng, required this.embedding});
}

class FaceMatchResult {
  final int uid;
  final double similarityPct;
  FaceMatchResult({required this.uid, required this.similarityPct});
}

class OfflineFaceService {
  OrtSession? _session;
  String _loadedModelPath = '';

  static Uint8List? normalizeDbImageBytes(dynamic rawVal) {
    if (rawVal == null) return null;
    Uint8List? bytes;
    if (rawVal is Uint8List) {
      bytes = rawVal;
    } else if (rawVal is List<int>) {
      bytes = Uint8List.fromList(rawVal);
    } else if (rawVal is String && rawVal.isNotEmpty) {
      try {
        bytes = base64Decode(rawVal);
      } catch (_) {
        bytes = Uint8List.fromList(latin1.encode(rawVal));
      }
    }
    if (bytes == null || bytes.length < 32) return null;

    int startIdx = 0;
    for (int i = 0; i < math.min(bytes.length - 4, 256); i++) {
      if (bytes[i] == 0xFF && bytes[i + 1] == 0xD8) {
        startIdx = i;
        break;
      }
      if (bytes[i] == 0x89 && bytes[i + 1] == 0x50 && bytes[i + 2] == 0x4E && bytes[i + 3] == 0x47) {
        startIdx = i;
        break;
      }
    }
    final sliced = startIdx > 0 ? bytes.sublist(startIdx) : bytes;

    if ((sliced[0] == 0xFF && sliced[1] == 0xD8) ||
        (sliced[0] == 0x89 && sliced[1] == 0x50 && sliced[2] == 0x4E && sliced[3] == 0x47)) {
      return sliced;
    }

    try {
      final decoded = img.decodeImage(sliced);
      if (decoded != null) {
        return Uint8List.fromList(img.encodePng(decoded));
      }
    } catch (_) {}
    return sliced;
  }

  static Future<String?> locateFaceDataDir(String dbPath, String savedDir) async {
    final candidates = <String>[
      if (savedDir.isNotEmpty) savedDir,
      if (dbPath.isNotEmpty) '${File(dbPath).parent.path}/face_index_data',
      '/storage/emulated/0/Download/face_index_data',
      '/storage/emulated/0/Documents/face_index_data',
      '/storage/emulated/0/وطن السجل المدني/face_index_data',
      '/storage/emulated/0/وطن/face_index_data',
      '/storage/emulated/0/face_index_data',
    ];
    for (final d in candidates) {
      final fIdx = File('$d/faces.index');
      final fIds = File('$d/faces_ids.npy');
      if (await fIdx.exists() && await fIds.exists()) {
        return d;
      }
    }
    return null;
  }

  Future<void> _ensureModelLoaded(String dirPath) async {
    final modelCandidates = [
      '$dirPath/w600k_r50.onnx',
      '$dirPath/model.onnx',
      '/storage/emulated/0/Download/w600k_r50.onnx',
      '/storage/emulated/0/face_index_data/w600k_r50.onnx',
    ];
    String? foundModel;
    for (final p in modelCandidates) {
      if (await File(p).exists()) {
        foundModel = p;
        break;
      }
    }
    if (foundModel == null) {
      throw Exception('لم يتم العثور على ملف النموذج (w600k_r50.onnx) داخل مجلد face_index_data!');
    }
    if (_session != null && _loadedModelPath == foundModel) return;

    OrtEnv.instance.init();
    final opts = OrtSessionOptions();
    _session = OrtSession.fromFile(File(foundModel), opts);
    _loadedModelPath = foundModel;
  }

  Float32List _runOnnxEmbedding(img.Image faceCrop112) {
    final inputFloats = Float32List(1 * 3 * 112 * 112);
    int rOff = 0;
    int gOff = 112 * 112;
    int bOff = 2 * 112 * 112;

    for (int y = 0; y < 112; y++) {
      for (int x = 0; x < 112; x++) {
        final px = faceCrop112.getPixel(x, y);
        inputFloats[rOff++] = (px.r.toDouble() - 127.5) / 127.5;
        inputFloats[gOff++] = (px.g.toDouble() - 127.5) / 127.5;
        inputFloats[bOff++] = (px.b.toDouble() - 127.5) / 127.5;
      }
    }

    final inputName = _session!.inputNames.first;
    final inputTensor = OrtValueTensor.createTensorWithDataList(inputFloats, [1, 3, 112, 112]);
    final runOpts = OrtRunOptions();
    final outputs = _session!.run(runOpts, {inputName: inputTensor});
    inputTensor.release();
    runOpts.release();

    final rawOut = outputs.first?.value;
    for (final o in outputs) {
      o?.release();
    }

    final vec = Float32List(512);
    if (rawOut is List && rawOut.isNotEmpty) {
      final flat = rawOut.first is List ? (rawOut.first as List) : rawOut;
      double normSq = 0.0;
      for (int i = 0; i < math.min(512, flat.length); i++) {
        final v = (flat[i] as num).toDouble();
        vec[i] = v;
        normSq += v * v;
      }
      final norm = math.sqrt(normSq);
      if (norm > 1e-8) {
        for (int i = 0; i < 512; i++) {
          vec[i] = vec[i] / norm;
        }
      }
    }
    return vec;
  }
