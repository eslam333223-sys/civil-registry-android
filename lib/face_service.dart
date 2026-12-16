import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:image/image.dart' as img;
import 'package:onnxruntime/onnxruntime.dart';
import 'package:video_thumbnail/video_thumbnail.dart';

class DetectedFaceItem {
  final int faceNum;
  final String label;
  final Uint8List cropPng;
  final Float32List embedding;
  DetectedFaceItem({
    required this.faceNum,
    String? label,
    required this.cropPng,
    required this.embedding,
  }) : label = label ?? '$faceNum';
}

class FaceMatchResult {
  final int uid;
  final double similarityPct;
  FaceMatchResult({required this.uid, required this.similarityPct});
}

class OfflineFaceService {
  OrtSession? _session;
  String _loadedModelPath = '';

  static Uint8List? _tryHexToBytes(String s) {
    final clean = s.replaceAll(RegExp(r'\s+'), '');
    if (clean.length < 64 || clean.length % 2 != 0) return null;
    if (!RegExp(r'^[0-9a-fA-F]+$').hasMatch(clean)) return null;
    final out = Uint8List(clean.length ~/ 2);
    for (int i = 0; i < out.length; i++) {
      out[i] = int.parse(clean.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }

  static Uint8List? normalizeDbImageBytes(dynamic rawVal) {
    if (rawVal == null) return null;
    Uint8List? bytes;
    if (rawVal is Uint8List) {
      bytes = rawVal;
    } else if (rawVal is List<int>) {
      bytes = Uint8List.fromList(rawVal);
    } else if (rawVal is String && rawVal.isNotEmpty) {
      final trimmed = rawVal.trim();
      bytes = _tryHexToBytes(trimmed);
      if (bytes == null) {
        try {
          bytes = base64Decode(trimmed);
        } catch (_) {
          bytes = Uint8List.fromList(latin1.encode(trimmed));
        }
      }
    }
    if (bytes == null || bytes.length < 32) return null;

    int startIdx = 0;
    final scanLimit = math.min(bytes.length - 8, 4096);
    for (int i = 0; i < scanLimit; i++) {
      if (bytes[i] == 0xFF && bytes[i + 1] == 0xD8 && bytes[i + 2] == 0xFF) {
        startIdx = i;
        break;
      }
      if (bytes[i] == 0x89 && bytes[i + 1] == 0x50 && bytes[i + 2] == 0x4E && bytes[i + 3] == 0x47) {
        startIdx = i;
        break;
      }
      if (bytes[i] == 0x52 && bytes[i + 1] == 0x49 && bytes[i + 2] == 0x46 && bytes[i + 3] == 0x46 &&
          bytes[i + 8] == 0x57 && bytes[i + 9] == 0x45 && bytes[i + 10] == 0x42 && bytes[i + 11] == 0x50) {
        startIdx = i;
        break;
      }
      if (bytes[i] == 0x42 && bytes[i + 1] == 0x4D && bytes[i + 6] == 0x00 && bytes[i + 7] == 0x00) {
        startIdx = i;
        break;
      }
    }

    final sliced = Uint8List.fromList(startIdx > 0 ? bytes.sublist(startIdx) : bytes);
    if (sliced.length < 18) return null;

    if (sliced[0] == 0xFF &&
        sliced[1] == 0xD8 &&
        sliced[2] == 0xFF &&
        sliced[3] == 0xE0 &&
        sliced[6] == 0x4A &&
        sliced[7] == 0x46 &&
        sliced[8] == 0x49 &&
        sliced[9] == 0x46) {
      if (sliced[14] == 0 && sliced[15] == 0) {
        sliced[15] = 1;
      }
      if (sliced[16] == 0 && sliced[17] == 0) {
        sliced[17] = 1;
      }
    }

    try {
      final decoded = img.decodeImage(sliced);
      if (decoded != null) {
        return Uint8List.fromList(img.encodePng(decoded));
      }
    } catch (_) {}

    if (sliced[0] == 0xFF && sliced[1] == 0xD8) {
      final patched = Uint8List(sliced.length + 2);
      patched.setAll(0, sliced);
      patched[sliced.length] = 0xFF;
      patched[sliced.length + 1] = 0xD9;
      try {
        final decoded2 = img.decodeImage(patched);
        if (decoded2 != null) {
          return Uint8List.fromList(img.encodePng(decoded2));
        }
      } catch (_) {}
      return patched;
    }

    return sliced;
  }

  static Future<String?> locateFaceDataDir(String dbPath, String savedDir) async {
    Future<bool> isValidDir(String d) async {
      if (d.isEmpty) return false;
      return await File('$d/faces.index').exists() && await File('$d/faces_ids.npy').exists();
    }

    if (await isValidDir(savedDir)) return savedDir;
    if (dbPath.isNotEmpty) {
      final nearDb = '${File(dbPath).parent.path}/face_index_data';
      if (await isValidDir(nearDb)) return nearDb;
    }

    final roots = <Directory>[Directory('/storage/emulated/0')];
    try {
      final storageDir = Directory('/storage');
      if (await storageDir.exists()) {
        await for (final entity in storageDir.list()) {
          if (entity is Directory && !entity.path.contains('emulated') && !entity.path.contains('self')) {
            roots.add(entity);
          }
        }
      }
    } catch (_) {}

    for (final root in roots) {
      if (!await root.exists()) continue;
      if (await isValidDir('${root.path}/face_index_data')) return '${root.path}/face_index_data';
      try {
        await for (final sub in root.list()) {
          if (sub is Directory) {
            final name = sub.path.split('/').last;
            if (name.startsWith('.') || name == 'Android') continue;
            if (await isValidDir('${sub.path}/face_index_data')) return '${sub.path}/face_index_data';
          }
        }
      } catch (_) {}
    }
    return null;
  }

  Future<void> _ensureModelLoaded(String dirPath) async {
    final modelCandidates = [
      '$dirPath/w600k_mbf.onnx',
      '$dirPath/w600k_r50.onnx',
      '$dirPath/model.onnx',
      '/storage/emulated/0/Download/w600k_mbf.onnx',
      '/storage/emulated/0/Download/w600k_r50.onnx',
    ];
    String? foundModel;
    for (final p in modelCandidates) {
      if (await File(p).exists()) {
        foundModel = p;
        break;
      }
    }
    if (foundModel == null) {
      throw Exception('لم يتم العثور على ملف النموذج (w600k_mbf.onnx أو w600k_r50.onnx) داخل مجلد face_index_data!');
    }
    if (_session != null && _loadedModelPath == foundModel) return;

    OrtEnv.instance.init();
    final opts = OrtSessionOptions();
    _session = OrtSession.fromFile(File(foundModel), opts);
    _loadedModelPath = foundModel;
  }
  img.Image _alignFace112(img.Image fullImg, Face face) {
    final pLeftEye = face.landmarks[FaceLandmarkType.leftEye]?.position;
    final pRightEye = face.landmarks[FaceLandmarkType.rightEye]?.position;
    final pNose = face.landmarks[FaceLandmarkType.noseBase]?.position;
    final pLeftMouth = face.landmarks[FaceLandmarkType.leftMouth]?.position;
    final pRightMouth = face.landmarks[FaceLandmarkType.rightMouth]?.position;

    if (pLeftEye != null && pRightEye != null && pNose != null && pLeftMouth != null && pRightMouth != null) {
      final imgLeftEye = pLeftEye.x < pRightEye.x ? pLeftEye : pRightEye;
      final imgRightEye = pLeftEye.x < pRightEye.x ? pRightEye : pLeftEye;
      final imgLeftMouth = pLeftMouth.x < pRightMouth.x ? pLeftMouth : pRightMouth;
      final imgRightMouth = pLeftMouth.x < pRightMouth.x ? pRightMouth : pLeftMouth;

      final src = <(double, double)>[
        (imgLeftEye.x.toDouble(), imgLeftEye.y.toDouble()),
        (imgRightEye.x.toDouble(), imgRightEye.y.toDouble()),
        (pNose.x.toDouble(), pNose.y.toDouble()),
        (imgLeftMouth.x.toDouble(), imgLeftMouth.y.toDouble()),
        (imgRightMouth.x.toDouble(), imgRightMouth.y.toDouble()),
      ];
      const dst = <(double, double)>[
        (38.2946, 51.6963),
        (73.5318, 51.5014),
        (56.0252, 71.7366),
        (41.5493, 92.3655),
        (70.7299, 92.2041),
      ];

      double srcMeanX = 0, srcMeanY = 0, dstMeanX = 0, dstMeanY = 0;
      for (int i = 0; i < 5; i++) {
        srcMeanX += src[i].$1;
        srcMeanY += src[i].$2;
        dstMeanX += dst[i].$1;
        dstMeanY += dst[i].$2;
      }
      srcMeanX /= 5.0;
      srcMeanY /= 5.0;
      dstMeanX /= 5.0;
      dstMeanY /= 5.0;

      double srcVar = 0, numA = 0, numB = 0;
      for (int i = 0; i < 5; i++) {
        final sx = src[i].$1 - srcMeanX;
        final sy = src[i].$2 - srcMeanY;
        final dx = dst[i].$1 - dstMeanX;
        final dy = dst[i].$2 - dstMeanY;
        srcVar += sx * sx + sy * sy;
        numA += sx * dx + sy * dy;
        numB += sx * dy - sy * dx;
      }

      if (srcVar > 1e-6) {
        final a = numA / srcVar;
        final b = numB / srcVar;
        final det = a * a + b * b;
        if (det > 1e-8) {
          final invA = a / det;
          final invB = b / det;
          final tx = dstMeanX - (a * srcMeanX - b * srcMeanY);
          final ty = dstMeanY - (b * srcMeanX + a * srcMeanY);

          final aligned = img.Image(width: 112, height: 112);
          for (int y = 0; y < 112; y++) {
            for (int x = 0; x < 112; x++) {
              final u = x - tx;
              final v = y - ty;
              final sx = (invA * u + invB * v).round().clamp(0, fullImg.width - 1);
              final sy = (-invB * u + invA * v).round().clamp(0, fullImg.height - 1);
              aligned.setPixel(x, y, fullImg.getPixel(sx, sy));
            }
          }
          return aligned;
        }
      }
    }

    final box = face.boundingBox;
    final x1 = math.max(0, (box.left - box.width * 0.10).round());
    final y1 = math.max(0, (box.top - box.height * 0.15).round());
    final x2 = math.min(fullImg.width, (box.right + box.width * 0.10).round());
    final y2 = math.min(fullImg.height, (box.bottom + box.height * 0.10).round());
    final crop = img.copyCrop(fullImg, x: x1, y: y1, width: math.max(1, x2 - x1), height: math.max(1, y2 - y1));
    return img.copyResize(crop, width: 112, height: 112, interpolation: img.Interpolation.linear);
  }

  Float32List _runOnnxEmbedding(img.Image faceCrop112) {
    final inputFloats = Float32List(1 * 3 * 112 * 112);
    int bOff = 0;
    int gOff = 112 * 112;
    int rOff = 2 * 112 * 112;

    for (int y = 0; y < 112; y++) {
      for (int x = 0; x < 112; x++) {
        final px = faceCrop112.getPixel(x, y);
        inputFloats[bOff++] = (px.b.toDouble() - 127.5) / 127.5;
        inputFloats[gOff++] = (px.g.toDouble() - 127.5) / 127.5;
        inputFloats[rOff++] = (px.r.toDouble() - 127.5) / 127.5;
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

  Future<List<DetectedFaceItem>> detectAndExtractFaces(String imagePath, String faceDataDir) async {
    await _ensureModelLoaded(faceDataDir);
    final rawBytes = await File(imagePath).readAsBytes();
    final decoded = img.decodeImage(rawBytes);
    if (decoded == null) {
      throw Exception('تعذر قراءة ملف الصورة المختار.');
    }
    final fullImg = img.bakeOrientation(decoded);

    final tempFile = File('${Directory.systemTemp.path}/oriented_face_query.jpg');
    await tempFile.writeAsBytes(img.encodeJpg(fullImg, quality: 95), flush: true);

    final detector = FaceDetector(
      options: FaceDetectorOptions(
        performanceMode: FaceDetectorMode.accurate,
        enableLandmarks: true,
        minFaceSize: 0.05,
      ),
    );

    final inputImage = InputImage.fromFilePath(tempFile.path);
    final faces = await detector.processImage(inputImage);
    await detector.close();

    if (faces.isEmpty) return [];

    faces.sort((a, b) => b.boundingBox.left.compareTo(a.boundingBox.left));
    final items = <DetectedFaceItem>[];

    for (int i = 0; i < faces.length; i++) {
      final box = faces[i].boundingBox;
      final bw = box.width;
      final bh = box.height;

      final x1 = math.max(0, (box.left - bw * 0.18).round());
      final y1 = math.max(0, (box.top - bh * 0.22).round());
      final x2 = math.min(fullImg.width, (box.right + bw * 0.18).round());
      final y2 = math.min(fullImg.height, (box.bottom + bh * 0.18).round());

      if (x2 - x1 < 16 || y2 - y1 < 16) continue;

      final previewCrop = img.copyCrop(fullImg, x: x1, y: y1, width: x2 - x1, height: y2 - y1);
      final aligned112 = _alignFace112(fullImg, faces[i]);

      final emb = _runOnnxEmbedding(aligned112);
      final pngBytes = Uint8List.fromList(img.encodePng(previewCrop));

      items.add(DetectedFaceItem(faceNum: i + 1, label: '${i + 1}', cropPng: pngBytes, embedding: emb));
    }
    return items;
  }

  Future<List<DetectedFaceItem>> detectAndExtractFacesFromVideo({
    required String videoPath,
    required String faceDataDir,
    required bool Function() isCancelled,
    required void Function(double progress, String timeStr, int foundCount) onProgress,
  }) async {
    await _ensureModelLoaded(faceDataDir);
    final detector = FaceDetector(
      options: FaceDetectorOptions(
        performanceMode: FaceDetectorMode.fast,
        enableLandmarks: true,
        minFaceSize: 0.08,
      ),
    );

    final uniqueFaces = <Map<String, dynamic>>[];
    const int maxScanSec = 300;
    final tempDir = Directory.systemTemp.path;
    int emptyStreak = 0;

    try {
      for (int sec = 0; sec <= maxScanSec; sec++) {
        if (isCancelled()) break;

        final frameBytes = await VideoThumbnail.thumbnailData(
          video: videoPath,
          imageFormat: ImageFormat.JPEG,
          timeMs: sec * 1000,
          maxWidth: 720,
          quality: 85,
        );
        if (frameBytes == null || frameBytes.isEmpty) {
          emptyStreak++;
          if (emptyStreak >= 2) break;
          continue;
        }
        emptyStreak = 0;

        final mm = (sec ~/ 60).toString().padLeft(2, '0');
        final ss = (sec % 60).toString().padLeft(2, '0');
        final timeTag = '$mm:$ss';
        onProgress((sec / maxScanSec).clamp(0.0, 0.99), timeTag, uniqueFaces.length);

        final decoded = img.decodeImage(frameBytes);
        if (decoded == null) continue;
        final fullImg = img.bakeOrientation(decoded);

        final frameFile = File('$tempDir/vid_frame_scan.jpg');
        await frameFile.writeAsBytes(frameBytes, flush: true);

        final faces = await detector.processImage(InputImage.fromFilePath(frameFile.path));
        if (faces.isEmpty) continue;

        for (final face in faces) {
          final box = face.boundingBox;
          final bw = box.width;
          final bh = box.height;
          if (bw < 32 || bh < 32) continue;

          final aligned112 = _alignFace112(fullImg, face);
          final emb = _runOnnxEmbedding(aligned112);

          Map<String, dynamic>? matchedExisting;
          for (final uf in uniqueFaces) {
            final existingEmb = uf['embedding'] as Float32List;
            double sim = 0.0;
            for (int d = 0; d < 512; d++) {
              sim += emb[d] * existingEmb[d];
            }
            if (sim >= 0.58) {
              matchedExisting = uf;
              break;
            }
          }

          final x1 = math.max(0, (box.left - bw * 0.20).round());
          final y1 = math.max(0, (box.top - bh * 0.25).round());
          final x2 = math.min(fullImg.width, (box.right + bw * 0.20).round());
          final y2 = math.min(fullImg.height, (box.bottom + bh * 0.20).round());
          final crop = img.copyCrop(fullImg, x: x1, y: y1, width: math.max(1, x2 - x1), height: math.max(1, y2 - y1));
          final qualityScore = bw * bh;

          if (matchedExisting == null) {
            uniqueFaces.add({
              'embedding': emb,
              'cropPng': Uint8List.fromList(img.encodePng(crop)),
              'timeStr': timeTag,
              'quality': qualityScore,
            });
          } else if (qualityScore > (matchedExisting['quality'] as double)) {
            matchedExisting['embedding'] = emb;
            matchedExisting['cropPng'] = Uint8List.fromList(img.encodePng(crop));
            matchedExisting['quality'] = qualityScore;
          }
        }
      }
    } finally {
      await detector.close();
    }

    final results = <DetectedFaceItem>[];
    for (int i = 0; i < uniqueFaces.length; i++) {
      final uf = uniqueFaces[i];
      results.add(DetectedFaceItem(
        faceNum: i + 1,
        label: '${i + 1} (الوقت ${uf['timeStr']})',
        cropPng: uf['cropPng'] as Uint8List,
        embedding: uf['embedding'] as Float32List,
      ));
    }
    return results;
  }

  static Float64List _buildFp16Lut() {
    final lut = Float64List(65536);
    for (int h = 0; h < 65536; h++) {
      final s = (h >> 15) & 0x0001;
      final e = (h >> 10) & 0x001F;
      final f = h & 0x03FF;
      if (e == 0) {
        lut[h] = f == 0 ? 0.0 : (s == 0 ? 1.0 : -1.0) * (f / 1024.0) * 6.103515625e-5;
      } else if (e == 31) {
        lut[h] = 0.0;
      } else {
        lut[h] = (s == 0 ? 1.0 : -1.0) * (1.0 + f / 1024.0) * math.pow(2.0, e - 15);
      }
    }
    return lut;
  }

  static (List<FaceMatchResult>, int) _searchWorker(Map<String, dynamic> args) {
    final queryVec = args['queryVec'] as Float32List;
    final faceDataDir = args['faceDataDir'] as String;
    final topK = args['topK'] as int;
    final minSimilarityPct = args['minSimilarityPct'] as double;

    final idsFile = File('$faceDataDir/faces_ids.npy');
    final idxFile = File('$faceDataDir/faces.index');

    final idsBytes = idsFile.readAsBytesSync();
    if (idsBytes.length < 128) {
      throw Exception('ملف faces_ids.npy تالف أو فارغ.');
    }
    final headerLen = idsBytes[8] | (idsBytes[9] << 8);
    final idsDataOffset = 10 + headerLen;
    final totalVectors = (idsBytes.length - idsDataOffset) ~/ 8;
    if (totalVectors <= 0) {
      throw Exception('لا توجد بيانات مفهرسة داخل faces_ids.npy.');
    }

    final idsByteData = ByteData.sublistView(idsBytes, idsDataOffset);
    final idsList = Int64List(totalVectors);
    for (int i = 0; i < totalVectors; i++) {
      idsList[i] = idsByteData.getInt64(i * 8, Endian.little);
    }

    final idxLen = idxFile.lengthSync();
    final isFp16 = (idxLen - totalVectors * 1024) >= 0 && (idxLen - totalVectors * 1024) < 4096;
    final vectorBytes = isFp16 ? 1024 : 2048;
    final faissHeaderSize = idxLen - (totalVectors * vectorBytes);
    if (faissHeaderSize < 0) {
      throw Exception('حجم ملف faces.index لا يتطابق مع عدد السجلات في faces_ids.npy.');
    }

    final lut = isFp16 ? _buildFp16Lut() : Float64List(0);
    final minDot = minSimilarityPct / 100.0;
    final topResults = <FaceMatchResult>[];
    final raf = idxFile.openSync(mode: FileMode.read);

    try {
      raf.setPositionSync(faissHeaderSize);
      const batchVectors = 32768;
      final buffer = Uint8List(batchVectors * vectorBytes);
      int processed = 0;

      while (processed < totalVectors) {
        final count = math.min(batchVectors, totalVectors - processed);
        final bytesRead = raf.readIntoSync(buffer, 0, count * vectorBytes);
        final actualCount = bytesRead ~/ vectorBytes;
        if (actualCount <= 0) break;

        if (isFp16) {
          final u16View = buffer.buffer.asUint16List(0, actualCount * 512);
          for (int v = 0; v < actualCount; v++) {
            final base = v * 512;
            double dot = 0.0;
            for (int d = 0; d < 512; d++) {
              dot += queryVec[d] * lut[u16View[base + d]];
            }
            if (dot >= minDot) {
              final pct = (dot * 100.0).clamp(0.0, 100.0);
              topResults.add(FaceMatchResult(uid: idsList[processed + v], similarityPct: pct));
            }
          }
        } else {
          final floatView = buffer.buffer.asFloat32List(0, actualCount * 512);
          for (int v = 0; v < actualCount; v++) {
            final base = v * 512;
            double dot = 0.0;
            for (int d = 0; d < 512; d++) {
              dot += queryVec[d] * floatView[base + d];
            }
            if (dot >= minDot) {
              final pct = (dot * 100.0).clamp(0.0, 100.0);
              topResults.add(FaceMatchResult(uid: idsList[processed + v], similarityPct: pct));
            }
          }
        }
        processed += actualCount;
      }
    } finally {
      raf.closeSync();
    }

    topResults.sort((a, b) => b.similarityPct.compareTo(a.similarityPct));
    final unique = <FaceMatchResult>[];
    final seen = <int>{};
    double? bestScore;

    for (final item in topResults) {
      if (seen.contains(item.uid)) continue;
      bestScore ??= item.similarityPct;
      if (bestScore >= 55.0 && item.similarityPct < 35.0) continue;
      seen.add(item.uid);
      unique.add(item);
      if (unique.length >= topK) break;
    }

    return (unique, totalVectors);
  }

  Future<(List<FaceMatchResult>, int)> searchInFaissFiles({
    required Float32List queryVec,
    required String faceDataDir,
    int topK = 15,
    double minSimilarityPct = 26.0,
  }) async {
    return await Isolate.run(() => _searchWorker({
      'queryVec': queryVec,
      'faceDataDir': faceDataDir,
      'topK': topK,
      'minSimilarityPct': minSimilarityPct,
    }));
  }
}
class FaceMatchItem {
  final int id;
  final double score;
  final String videoTime;
  FaceMatchItem({required this.id, required this.score, this.videoTime = ''});
}

extension OfflineFaceServiceCompat on OfflineFaceService {
  Future<List<FaceMatchItem>> searchByImage({
    required Uint8List imageBytes,
    required String faceDataDir,
    int topK = 30,
  }) async {
    final tmpFile = File('${Directory.systemTemp.path}/query_face_${DateTime.now().millisecondsSinceEpoch}.jpg');
    await tmpFile.writeAsBytes(imageBytes, flush: true);
    final faces = await detectAndExtractFaces(tmpFile.path, faceDataDir);
    if (faces.isEmpty) return [];

    final bestMap = <int, FaceMatchItem>{};
    for (final f in faces) {
      final (matches, _) = await searchInFaissFiles(
        queryVec: f.embedding,
        faceDataDir: faceDataDir,
        topK: topK,
      );
      for (final m in matches) {
        final sc = m.similarityPct / 100.0;
        final prev = bestMap[m.uid];
        if (prev == null || sc > prev.score) {
          bestMap[m.uid] = FaceMatchItem(id: m.uid, score: sc);
        }
      }
    }
    final list = bestMap.values.toList()..sort((a, b) => b.score.compareTo(a.score));
    return list.take(topK).toList();
  }

  Future<List<FaceMatchItem>> searchByVideo({
    required String videoPath,
    required String faceDataDir,
    int topK = 40,
    void Function(String msg)? onProgress,
  }) async {
    final faces = await detectAndExtractFacesFromVideo(
      videoPath: videoPath,
      faceDataDir: faceDataDir,
      isCancelled: () => false,
      onProgress: (progress, timeStr, foundCount) {
        if (onProgress != null) {
          onProgress('جاري فحص الفيديو ($timeStr) - تم رصد $foundCount وجه...');
        }
      },
    );
    if (faces.isEmpty) return [];

    final bestMap = <int, FaceMatchItem>{};
    for (final f in faces) {
      final (matches, _) = await searchInFaissFiles(
        queryVec: f.embedding,
        faceDataDir: faceDataDir,
        topK: 10,
      );
      for (final m in matches) {
        final sc = m.similarityPct / 100.0;
        final prev = bestMap[m.uid];
        if (prev == null || sc > prev.score) {
          bestMap[m.uid] = FaceMatchItem(id: m.uid, score: sc, videoTime: f.label);
        }
      }
    }
    final list = bestMap.values.toList()..sort((a, b) => b.score.compareTo(a.score));
    return list.take(topK).toList();
  }
}
