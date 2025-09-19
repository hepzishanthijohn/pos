import 'package:flutter/material.dart';

enum SnackBarType { success, error, warning }

void showCustomSnackBar({
  required BuildContext context,
  String title = '',
  required String message,
  IconData? icon,
  Duration duration = const Duration(seconds: 3),
  bool isError = false,
  SnackBarType? type,
}) {
  final screenWidth = MediaQuery.of(context).size.width;

  // Map SnackBarType to color
  Color backgroundColor;
  Color textColor; // <-- new text color
  Color subTextColor; // <-- for message (slightly dimmer)

  switch (type) {
    case SnackBarType.success:
      backgroundColor = const Color.fromARGB(255, 2, 170, 7);
      textColor = Colors.white;
      subTextColor = Colors.white70;
      break;

    case SnackBarType.error:
      backgroundColor = Colors.red;
      textColor = Colors.white;
      subTextColor = Colors.white70;
      break;

    case SnackBarType.warning:
      backgroundColor = const Color(0xFFFFC107); // gold
      textColor = Colors.black; // ✅ black text
      subTextColor = Colors.black87;
      break;

    default:
      backgroundColor = Colors.grey.shade800;
      textColor = Colors.white;
      subTextColor = Colors.white70;
  }

  final snackBar = SnackBar(
    behavior: SnackBarBehavior.floating,
    duration: duration,
    backgroundColor: Colors.transparent,
    elevation: 0,
    content: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: screenWidth < 380 ? screenWidth * 0.9 : 300,
          ),
          child: Material(
            elevation: 6,
            borderRadius: BorderRadius.circular(14),
            shadowColor: Colors.black54,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 5),
              decoration: BoxDecoration(
                color: backgroundColor,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: isError
                      ? Colors.redAccent.withOpacity(0.75)
                      : Colors.white24,
                  width: 1.2,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null)
                    Icon(
                      icon,
                      color: textColor, // ✅ dynamic color
                      size: 26,
                    ),
                  if (icon != null) const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (title.isNotEmpty)
                          Text(
                            title,
                            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: textColor, // ✅ dynamic color
                                ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        Text(
                          message,
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                color: subTextColor, // ✅ dynamic color
                              ),
                          overflow: TextOverflow.ellipsis,
                          maxLines: 2,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close, color: subTextColor, size: 20), // ✅ dynamic color
                    splashRadius: 18,
                    onPressed: () {
                      ScaffoldMessenger.of(context).hideCurrentSnackBar();
                    },
                    tooltip: 'Dismiss',
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    ),
  );

  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(snackBar);
}
