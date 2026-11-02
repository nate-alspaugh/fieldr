import 'dart:typed_data';

import 'package:record/record.dart';

Future<Stream<Uint8List>> startMonoMic(
  AudioRecorder recorder,
  RecordConfig asked,
) =>
    recorder.startStream(asked);
