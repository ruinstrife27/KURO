// Defines the shared Moods & Moments catalog used by Home and Search.
// It owns mood metadata and discovery queries; it must not fetch songs or play audio.
// Covers are not stored here: MoodEngine draws them from the listener's own songs.
import 'package:flutter/material.dart';

class MoodCatalog {
  static const List<Map<String, dynamic>> items = [
    {
      'title': 'Late Night Drive',
      'query': 'late night rnb pop lofi songs',
      'genres': ['R&B', 'Pop', 'Lo-Fi'],
      'energy': 'low',
      'color': Color(0xFF1D4ED8),
    },
    {
      'title': 'Focus Mode',
      'query': 'focus study instrumental lofi ambient music',
      'genres': ['Lo-Fi', 'Ambient', 'Instrumental'],
      'energy': 'low',
      'color': Color(0xFF7C3AED),
    },
    {
      'title': 'Chill & Relax',
      'query': 'chill acoustic relaxing songs',
      'genres': ['Acoustic', 'Indie', 'Lo-Fi'],
      'energy': 'low',
      'color': Color(0xFF0D9488),
    },
    {
      'title': 'OPM Essentials',
      'query': 'OPM Filipino pop hits songs',
      'genres': ['OPM', 'Pop', 'R&B'],
      'energy': 'medium',
      'color': Color(0xFFE11D48),
    },
    {
      'title': 'Workout Energy',
      'query': 'workout hip hop rap pop energetic songs',
      'genres': ['Hip-Hop', 'Rap', 'Pop'],
      'energy': 'high',
      'color': Color(0xFFEA580C),
    },
    {
      'title': 'Indie Discovery',
      'query': 'indie alternative acoustic new music',
      'genres': ['Indie', 'Alternative', 'Acoustic'],
      'energy': 'medium',
      'color': Color(0xFF059669),
    },
  ];

  static Map<String, dynamic> byTitle(String title) =>
      items.firstWhere((item) => item['title'] == title, orElse: () => items.first);
}
