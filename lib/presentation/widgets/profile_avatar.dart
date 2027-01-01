import 'dart:io';

import 'package:flutter/material.dart';

import '../../data/profile_service.dart';

/// Round user photo with a friendly fallback: initials when a name
/// is set, otherwise a person icon. (KharchaBook pattern.)
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({
    super.key,
    required this.name,
    required this.photoPath,
    this.radius = 20,
  });

  final String name;
  final String? photoPath;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final path = photoPath;
    final hasPhoto = path != null && path.isNotEmpty && File(path).existsSync();
    final initials = ProfileService.initials(name);
    return CircleAvatar(
      radius: radius,
      backgroundColor: scheme.primaryContainer,
      foregroundColor: scheme.onPrimaryContainer,
      backgroundImage: hasPhoto ? FileImage(File(path)) : null,
      key: hasPhoto
          ? ValueKey(
              'profile-photo-${File(path).lastModifiedSync().millisecondsSinceEpoch}-${File(path).lengthSync()}')
          : null,
      child: hasPhoto
          ? null
          : (initials.isNotEmpty
              ? Text(
                  initials,
                  style: TextStyle(
                    fontSize: radius * 0.8,
                    fontWeight: FontWeight.bold,
                    color: scheme.onPrimaryContainer,
                  ),
                )
              : Icon(Icons.person,
                  size: radius * 1.1, color: scheme.onPrimaryContainer)),
    );
  }
}
