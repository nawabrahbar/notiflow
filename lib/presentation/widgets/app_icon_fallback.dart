import 'package:flutter/material.dart';

enum AppIconContext { standard, details, activity }

IconData appIconFallback(
  String name, {
  AppIconContext context = AppIconContext.standard,
}) {
  final lower = name.toLowerCase();
  final activity = context == AppIconContext.activity;
  if (lower.contains('chat') ||
      lower.contains('whatsapp') ||
      lower.contains('telegram') ||
      (activity && lower.contains('signal')) ||
      lower.contains('message')) {
    return Icons.chat_bubble_rounded;
  }
  if (lower.contains('slack') ||
      lower.contains('team') ||
      lower.contains('meet') ||
      (activity && lower.contains('discord'))) {
    return Icons.workspaces_rounded;
  }
  if (lower.contains('mail') ||
      lower.contains('gmail') ||
      lower.contains('outlook')) {
    return Icons.mail_rounded;
  }
  if (lower.contains('insta') ||
      lower.contains('photo') ||
      lower.contains('camera')) {
    return Icons.photo_camera_rounded;
  }
  if (activity) {
    if (lower.contains('phone') ||
        lower.contains('call') ||
        lower.contains('dialer')) {
      return Icons.call_rounded;
    }
    return Icons.notifications_paused_rounded;
  }
  if (lower.contains('tweet') ||
      lower.contains('twitter') ||
      lower.contains('x')) {
    return Icons.tag_rounded;
  }
  return context == AppIconContext.details
      ? Icons.apps_rounded
      : Icons.widgets_rounded;
}
