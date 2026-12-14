import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_sharing_intent/flutter_sharing_intent.dart';
import 'package:flutter_sharing_intent/model/sharing_file.dart';
import 'package:flutter_sharing_intent_example/shared_file_preview.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  late StreamSubscription _intentDataStreamSubscription;
  List<SharedFile>? list;

  @override
  void initState() {
    initSharingListener();

    super.initState();
  }

  void initSharingListener() {
    // One stream for everything shared into the app: first the content that
    // launched it (app was closed), then every later share (app in memory,
    // foreground or background). Each share is delivered exactly once.
    //
    // The lower-level equivalent is getMediaStream() for sharing coming from
    // outside the app while the app is in memory, plus getInitialSharing() for
    // sharing coming from outside the app while the app is closed.
    _intentDataStreamSubscription = FlutterSharingIntent.instance.sharedFiles
        .listen((List<SharedFile> value) {
      setState(() {
        list = value;
      });
      _handleSharedFiles(value);
    }, onError: (err) {
      if (kDebugMode) {
        print("Shared: sharedFiles error: $err");
      }
    });
  }

  void _handleSharedFiles(List<SharedFile> sharedFiles) {
    for (final file in sharedFiles) {
      if (kDebugMode) {
        print("Shared item: $file");
      }
      switch (file.type) {
        case SharedMediaType.URL:
          if (kDebugMode) {
            print("Shared URL: ${file.value}");
          }
        case SharedMediaType.TEXT:
          if (kDebugMode) {
            print("Shared text: ${file.value}");
          }
        case SharedMediaType.IMAGE:
          if (kDebugMode) {
            print("Shared image path: ${file.value}");
          }
        case SharedMediaType.VIDEO:
          if (kDebugMode) {
            print(
                "Shared video path: ${file.value}, thumbnail: ${file.thumbnail}");
          }
        case SharedMediaType.FILE:
          if (kDebugMode) {
            print(
                "Shared file path: ${file.value}, mimeType: ${file.mimeType}");
          }
        default:
          if (kDebugMode) {
            print("Shared other: ${file.value}");
          }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        appBar: AppBar(
          title: const Text('Plugin example app'),
        ),
        body: (list == null || list!.isEmpty)
            ? const Center(child: Text('Sharing data: nothing shared yet'))
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                children: [
                  Text('Sharing data (${list!.length})',
                      style: Theme.of(context).textTheme.titleMedium),
                  for (final file in list!) SharedFilePreview(file: file),
                ],
              ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () {
            FlutterSharingIntent.instance.shareDebugLogs();
          },
          icon: const Icon(Icons.bug_report),
          label: const Text('Share Logs'),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _intentDataStreamSubscription.cancel();
    super.dispose();
  }
}
