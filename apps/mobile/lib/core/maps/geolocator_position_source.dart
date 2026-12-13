import 'dart:async';

import 'package:geolocator/geolocator.dart';

import 'position_source.dart';

/// [PositionSource] backed by `geolocator`, one-shot only.
///
/// No position stream, no background service, no interval subscription: the app
/// asks once, when the user taps, and drops the result afterwards.
class GeolocatorPositionSource implements PositionSource {
  const GeolocatorPositionSource();

  @override
  Future<bool> isServiceEnabled() => Geolocator.isLocationServiceEnabled();

  @override
  Future<GeoPermission> checkPermission() async =>
      _mapPermission(await Geolocator.checkPermission());

  @override
  Future<GeoPermission> requestPermission() async =>
      _mapPermission(await Geolocator.requestPermission());

  @override
  Future<GeoFix> currentFix({required Duration timeout}) async {
    final position = await Geolocator.getCurrentPosition(
      locationSettings: LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: timeout,
      ),
    );
    return GeoFix(
      latitude: position.latitude,
      longitude: position.longitude,
      accuracyMeters: position.accuracy,
      capturedAtUtc: position.timestamp.toUtc(),
    );
  }

  GeoPermission _mapPermission(LocationPermission permission) {
    return switch (permission) {
      LocationPermission.always ||
      LocationPermission.whileInUse => GeoPermission.granted,
      LocationPermission.denied => GeoPermission.denied,
      LocationPermission.deniedForever => GeoPermission.deniedForever,
      LocationPermission.unableToDetermine => GeoPermission.unavailable,
    };
  }
}
