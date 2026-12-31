import 'package:flutter/material.dart';

import '../../core/site_localization.dart';

Future<void> showEditionExhibit(
  BuildContext context,
  String path,
  String label,
) => showDialog<void>(
  context: context,
  useSafeArea: false,
  builder: (ctx) => Dialog.fullscreen(
    backgroundColor: const Color(0xfa0e111c),
    child: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IconButton(
                  autofocus: true,
                  tooltip: siteTranslate(ctx, '关闭'),
                  onPressed: () => Navigator.of(ctx).pop(),
                  icon: const Icon(Icons.close, color: Colors.white),
                ),
              ],
            ),
          ),
          Expanded(
            child: InteractiveViewer(
              minScale: 1,
              maxScale: 6,
              child: SizedBox.expand(
                child: Image.asset(
                  path,
                  fit: BoxFit.contain,
                  semanticLabel: label,
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  ),
);
