import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

bool sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// "10:42 AM" today, "Yesterday", else "12 Dec".
String listTime(DateTime t, {DateTime? now}) {
  final today = now ?? DateTime.now();
  if (sameDay(t, today)) return DateFormat('h:mm a').format(t);
  if (sameDay(t, today.subtract(const Duration(days: 1)))) return 'Yesterday';
  if (t.year == today.year) return DateFormat('d MMM').format(t);
  return DateFormat('d MMM yyyy').format(t);
}

String bubbleTime(DateTime t) => DateFormat('h:mm a').format(t);

/// Day separator label: "Today", "Yesterday", "Monday 15 Dec", "3 Mar 2025".
String dayLabel(DateTime t, {DateTime? now}) {
  final today = now ?? DateTime.now();
  if (sameDay(t, today)) return 'Today';
  if (sameDay(t, today.subtract(const Duration(days: 1)))) return 'Yesterday';
  if (today.difference(t).inDays < 7) return DateFormat('EEEE d MMM').format(t);
  if (t.year == today.year) return DateFormat('d MMM').format(t);
  return DateFormat('d MMM yyyy').format(t);
}

const _avatarColors = [
  Color(0xFF6C5CE7),
  Color(0xFFEF2E73),
  Color(0xFF0EA5E9),
  Color(0xFF10B981),
  Color(0xFFF59E0B),
  Color(0xFF8B5CF6),
];

/// Stable per-name colour, for classroom avatars and sender names.
Color nameColor(String name) =>
    _avatarColors[name.codeUnits.fold<int>(0, (a, b) => a + b) % _avatarColors.length];

String initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
  if (parts.isEmpty) return '?';
  return parts.take(2).map((p) => p[0].toUpperCase()).join();
}

const roleColors = {
  'admin': Color(0xFFEF2E73),
  'teacher': Color(0xFF0EA5E9),
  'family': Color(0xFF757575),
};
