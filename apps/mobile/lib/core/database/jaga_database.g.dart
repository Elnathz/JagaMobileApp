// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'jaga_database.dart';

// ignore_for_file: type=lint
class $PublicVolcanoesTable extends PublicVolcanoes
    with TableInfo<$PublicVolcanoesTable, PublicVolcanoRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PublicVolcanoesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sourceKeyMeta = const VerificationMeta(
    'sourceKey',
  );
  @override
  late final GeneratedColumn<String> sourceKey = GeneratedColumn<String>(
    'source_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _dataModeMeta = const VerificationMeta(
    'dataMode',
  );
  @override
  late final GeneratedColumn<String> dataMode = GeneratedColumn<String>(
    'data_mode',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _coordsVerifiedMeta = const VerificationMeta(
    'coordsVerified',
  );
  @override
  late final GeneratedColumn<bool> coordsVerified = GeneratedColumn<bool>(
    'coords_verified',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("coords_verified" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _latitudeMeta = const VerificationMeta(
    'latitude',
  );
  @override
  late final GeneratedColumn<double> latitude = GeneratedColumn<double>(
    'latitude',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _longitudeMeta = const VerificationMeta(
    'longitude',
  );
  @override
  late final GeneratedColumn<double> longitude = GeneratedColumn<double>(
    'longitude',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _latestLevelRawMeta = const VerificationMeta(
    'latestLevelRaw',
  );
  @override
  late final GeneratedColumn<String> latestLevelRaw = GeneratedColumn<String>(
    'latest_level_raw',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _activitySinceUtcMeta = const VerificationMeta(
    'activitySinceUtc',
  );
  @override
  late final GeneratedColumn<DateTime> activitySinceUtc =
      GeneratedColumn<DateTime>(
        'activity_since_utc',
        aliasedName,
        true,
        type: DriftSqlType.dateTime,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _activityCheckedAtUtcMeta =
      const VerificationMeta('activityCheckedAtUtc');
  @override
  late final GeneratedColumn<DateTime> activityCheckedAtUtc =
      GeneratedColumn<DateTime>(
        'activity_checked_at_utc',
        aliasedName,
        true,
        type: DriftSqlType.dateTime,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _activityValidUntilUtcMeta =
      const VerificationMeta('activityValidUntilUtc');
  @override
  late final GeneratedColumn<DateTime> activityValidUntilUtc =
      GeneratedColumn<DateTime>(
        'activity_valid_until_utc',
        aliasedName,
        true,
        type: DriftSqlType.dateTime,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _cachedAtUtcMeta = const VerificationMeta(
    'cachedAtUtc',
  );
  @override
  late final GeneratedColumn<DateTime> cachedAtUtc = GeneratedColumn<DateTime>(
    'cached_at_utc',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    sourceKey,
    name,
    dataMode,
    coordsVerified,
    latitude,
    longitude,
    latestLevelRaw,
    activitySinceUtc,
    activityCheckedAtUtc,
    activityValidUntilUtc,
    cachedAtUtc,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'public_volcanoes';
  @override
  VerificationContext validateIntegrity(
    Insertable<PublicVolcanoRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('source_key')) {
      context.handle(
        _sourceKeyMeta,
        sourceKey.isAcceptableOrUnknown(data['source_key']!, _sourceKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_sourceKeyMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('data_mode')) {
      context.handle(
        _dataModeMeta,
        dataMode.isAcceptableOrUnknown(data['data_mode']!, _dataModeMeta),
      );
    } else if (isInserting) {
      context.missing(_dataModeMeta);
    }
    if (data.containsKey('coords_verified')) {
      context.handle(
        _coordsVerifiedMeta,
        coordsVerified.isAcceptableOrUnknown(
          data['coords_verified']!,
          _coordsVerifiedMeta,
        ),
      );
    }
    if (data.containsKey('latitude')) {
      context.handle(
        _latitudeMeta,
        latitude.isAcceptableOrUnknown(data['latitude']!, _latitudeMeta),
      );
    }
    if (data.containsKey('longitude')) {
      context.handle(
        _longitudeMeta,
        longitude.isAcceptableOrUnknown(data['longitude']!, _longitudeMeta),
      );
    }
    if (data.containsKey('latest_level_raw')) {
      context.handle(
        _latestLevelRawMeta,
        latestLevelRaw.isAcceptableOrUnknown(
          data['latest_level_raw']!,
          _latestLevelRawMeta,
        ),
      );
    }
    if (data.containsKey('activity_since_utc')) {
      context.handle(
        _activitySinceUtcMeta,
        activitySinceUtc.isAcceptableOrUnknown(
          data['activity_since_utc']!,
          _activitySinceUtcMeta,
        ),
      );
    }
    if (data.containsKey('activity_checked_at_utc')) {
      context.handle(
        _activityCheckedAtUtcMeta,
        activityCheckedAtUtc.isAcceptableOrUnknown(
          data['activity_checked_at_utc']!,
          _activityCheckedAtUtcMeta,
        ),
      );
    }
    if (data.containsKey('activity_valid_until_utc')) {
      context.handle(
        _activityValidUntilUtcMeta,
        activityValidUntilUtc.isAcceptableOrUnknown(
          data['activity_valid_until_utc']!,
          _activityValidUntilUtcMeta,
        ),
      );
    }
    if (data.containsKey('cached_at_utc')) {
      context.handle(
        _cachedAtUtcMeta,
        cachedAtUtc.isAcceptableOrUnknown(
          data['cached_at_utc']!,
          _cachedAtUtcMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_cachedAtUtcMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  PublicVolcanoRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PublicVolcanoRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      sourceKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source_key'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      dataMode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}data_mode'],
      )!,
      coordsVerified: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}coords_verified'],
      )!,
      latitude: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}latitude'],
      ),
      longitude: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}longitude'],
      ),
      latestLevelRaw: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}latest_level_raw'],
      ),
      activitySinceUtc: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}activity_since_utc'],
      ),
      activityCheckedAtUtc: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}activity_checked_at_utc'],
      ),
      activityValidUntilUtc: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}activity_valid_until_utc'],
      ),
      cachedAtUtc: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}cached_at_utc'],
      )!,
    );
  }

  @override
  $PublicVolcanoesTable createAlias(String alias) {
    return $PublicVolcanoesTable(attachedDatabase, alias);
  }
}

class PublicVolcanoRow extends DataClass
    implements Insertable<PublicVolcanoRow> {
  final String id;
  final String sourceKey;
  final String name;
  final String dataMode;
  final bool coordsVerified;
  final double? latitude;
  final double? longitude;
  final String? latestLevelRaw;
  final DateTime? activitySinceUtc;
  final DateTime? activityCheckedAtUtc;
  final DateTime? activityValidUntilUtc;
  final DateTime cachedAtUtc;
  const PublicVolcanoRow({
    required this.id,
    required this.sourceKey,
    required this.name,
    required this.dataMode,
    required this.coordsVerified,
    this.latitude,
    this.longitude,
    this.latestLevelRaw,
    this.activitySinceUtc,
    this.activityCheckedAtUtc,
    this.activityValidUntilUtc,
    required this.cachedAtUtc,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['source_key'] = Variable<String>(sourceKey);
    map['name'] = Variable<String>(name);
    map['data_mode'] = Variable<String>(dataMode);
    map['coords_verified'] = Variable<bool>(coordsVerified);
    if (!nullToAbsent || latitude != null) {
      map['latitude'] = Variable<double>(latitude);
    }
    if (!nullToAbsent || longitude != null) {
      map['longitude'] = Variable<double>(longitude);
    }
    if (!nullToAbsent || latestLevelRaw != null) {
      map['latest_level_raw'] = Variable<String>(latestLevelRaw);
    }
    if (!nullToAbsent || activitySinceUtc != null) {
      map['activity_since_utc'] = Variable<DateTime>(activitySinceUtc);
    }
    if (!nullToAbsent || activityCheckedAtUtc != null) {
      map['activity_checked_at_utc'] = Variable<DateTime>(activityCheckedAtUtc);
    }
    if (!nullToAbsent || activityValidUntilUtc != null) {
      map['activity_valid_until_utc'] = Variable<DateTime>(
        activityValidUntilUtc,
      );
    }
    map['cached_at_utc'] = Variable<DateTime>(cachedAtUtc);
    return map;
  }

  PublicVolcanoesCompanion toCompanion(bool nullToAbsent) {
    return PublicVolcanoesCompanion(
      id: Value(id),
      sourceKey: Value(sourceKey),
      name: Value(name),
      dataMode: Value(dataMode),
      coordsVerified: Value(coordsVerified),
      latitude: latitude == null && nullToAbsent
          ? const Value.absent()
          : Value(latitude),
      longitude: longitude == null && nullToAbsent
          ? const Value.absent()
          : Value(longitude),
      latestLevelRaw: latestLevelRaw == null && nullToAbsent
          ? const Value.absent()
          : Value(latestLevelRaw),
      activitySinceUtc: activitySinceUtc == null && nullToAbsent
          ? const Value.absent()
          : Value(activitySinceUtc),
      activityCheckedAtUtc: activityCheckedAtUtc == null && nullToAbsent
          ? const Value.absent()
          : Value(activityCheckedAtUtc),
      activityValidUntilUtc: activityValidUntilUtc == null && nullToAbsent
          ? const Value.absent()
          : Value(activityValidUntilUtc),
      cachedAtUtc: Value(cachedAtUtc),
    );
  }

  factory PublicVolcanoRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PublicVolcanoRow(
      id: serializer.fromJson<String>(json['id']),
      sourceKey: serializer.fromJson<String>(json['sourceKey']),
      name: serializer.fromJson<String>(json['name']),
      dataMode: serializer.fromJson<String>(json['dataMode']),
      coordsVerified: serializer.fromJson<bool>(json['coordsVerified']),
      latitude: serializer.fromJson<double?>(json['latitude']),
      longitude: serializer.fromJson<double?>(json['longitude']),
      latestLevelRaw: serializer.fromJson<String?>(json['latestLevelRaw']),
      activitySinceUtc: serializer.fromJson<DateTime?>(
        json['activitySinceUtc'],
      ),
      activityCheckedAtUtc: serializer.fromJson<DateTime?>(
        json['activityCheckedAtUtc'],
      ),
      activityValidUntilUtc: serializer.fromJson<DateTime?>(
        json['activityValidUntilUtc'],
      ),
      cachedAtUtc: serializer.fromJson<DateTime>(json['cachedAtUtc']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'sourceKey': serializer.toJson<String>(sourceKey),
      'name': serializer.toJson<String>(name),
      'dataMode': serializer.toJson<String>(dataMode),
      'coordsVerified': serializer.toJson<bool>(coordsVerified),
      'latitude': serializer.toJson<double?>(latitude),
      'longitude': serializer.toJson<double?>(longitude),
      'latestLevelRaw': serializer.toJson<String?>(latestLevelRaw),
      'activitySinceUtc': serializer.toJson<DateTime?>(activitySinceUtc),
      'activityCheckedAtUtc': serializer.toJson<DateTime?>(
        activityCheckedAtUtc,
      ),
      'activityValidUntilUtc': serializer.toJson<DateTime?>(
        activityValidUntilUtc,
      ),
      'cachedAtUtc': serializer.toJson<DateTime>(cachedAtUtc),
    };
  }

  PublicVolcanoRow copyWith({
    String? id,
    String? sourceKey,
    String? name,
    String? dataMode,
    bool? coordsVerified,
    Value<double?> latitude = const Value.absent(),
    Value<double?> longitude = const Value.absent(),
    Value<String?> latestLevelRaw = const Value.absent(),
    Value<DateTime?> activitySinceUtc = const Value.absent(),
    Value<DateTime?> activityCheckedAtUtc = const Value.absent(),
    Value<DateTime?> activityValidUntilUtc = const Value.absent(),
    DateTime? cachedAtUtc,
  }) => PublicVolcanoRow(
    id: id ?? this.id,
    sourceKey: sourceKey ?? this.sourceKey,
    name: name ?? this.name,
    dataMode: dataMode ?? this.dataMode,
    coordsVerified: coordsVerified ?? this.coordsVerified,
    latitude: latitude.present ? latitude.value : this.latitude,
    longitude: longitude.present ? longitude.value : this.longitude,
    latestLevelRaw: latestLevelRaw.present
        ? latestLevelRaw.value
        : this.latestLevelRaw,
    activitySinceUtc: activitySinceUtc.present
        ? activitySinceUtc.value
        : this.activitySinceUtc,
    activityCheckedAtUtc: activityCheckedAtUtc.present
        ? activityCheckedAtUtc.value
        : this.activityCheckedAtUtc,
    activityValidUntilUtc: activityValidUntilUtc.present
        ? activityValidUntilUtc.value
        : this.activityValidUntilUtc,
    cachedAtUtc: cachedAtUtc ?? this.cachedAtUtc,
  );
  PublicVolcanoRow copyWithCompanion(PublicVolcanoesCompanion data) {
    return PublicVolcanoRow(
      id: data.id.present ? data.id.value : this.id,
      sourceKey: data.sourceKey.present ? data.sourceKey.value : this.sourceKey,
      name: data.name.present ? data.name.value : this.name,
      dataMode: data.dataMode.present ? data.dataMode.value : this.dataMode,
      coordsVerified: data.coordsVerified.present
          ? data.coordsVerified.value
          : this.coordsVerified,
      latitude: data.latitude.present ? data.latitude.value : this.latitude,
      longitude: data.longitude.present ? data.longitude.value : this.longitude,
      latestLevelRaw: data.latestLevelRaw.present
          ? data.latestLevelRaw.value
          : this.latestLevelRaw,
      activitySinceUtc: data.activitySinceUtc.present
          ? data.activitySinceUtc.value
          : this.activitySinceUtc,
      activityCheckedAtUtc: data.activityCheckedAtUtc.present
          ? data.activityCheckedAtUtc.value
          : this.activityCheckedAtUtc,
      activityValidUntilUtc: data.activityValidUntilUtc.present
          ? data.activityValidUntilUtc.value
          : this.activityValidUntilUtc,
      cachedAtUtc: data.cachedAtUtc.present
          ? data.cachedAtUtc.value
          : this.cachedAtUtc,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PublicVolcanoRow(')
          ..write('id: $id, ')
          ..write('sourceKey: $sourceKey, ')
          ..write('name: $name, ')
          ..write('dataMode: $dataMode, ')
          ..write('coordsVerified: $coordsVerified, ')
          ..write('latitude: $latitude, ')
          ..write('longitude: $longitude, ')
          ..write('latestLevelRaw: $latestLevelRaw, ')
          ..write('activitySinceUtc: $activitySinceUtc, ')
          ..write('activityCheckedAtUtc: $activityCheckedAtUtc, ')
          ..write('activityValidUntilUtc: $activityValidUntilUtc, ')
          ..write('cachedAtUtc: $cachedAtUtc')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    sourceKey,
    name,
    dataMode,
    coordsVerified,
    latitude,
    longitude,
    latestLevelRaw,
    activitySinceUtc,
    activityCheckedAtUtc,
    activityValidUntilUtc,
    cachedAtUtc,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PublicVolcanoRow &&
          other.id == this.id &&
          other.sourceKey == this.sourceKey &&
          other.name == this.name &&
          other.dataMode == this.dataMode &&
          other.coordsVerified == this.coordsVerified &&
          other.latitude == this.latitude &&
          other.longitude == this.longitude &&
          other.latestLevelRaw == this.latestLevelRaw &&
          other.activitySinceUtc == this.activitySinceUtc &&
          other.activityCheckedAtUtc == this.activityCheckedAtUtc &&
          other.activityValidUntilUtc == this.activityValidUntilUtc &&
          other.cachedAtUtc == this.cachedAtUtc);
}

class PublicVolcanoesCompanion extends UpdateCompanion<PublicVolcanoRow> {
  final Value<String> id;
  final Value<String> sourceKey;
  final Value<String> name;
  final Value<String> dataMode;
  final Value<bool> coordsVerified;
  final Value<double?> latitude;
  final Value<double?> longitude;
  final Value<String?> latestLevelRaw;
  final Value<DateTime?> activitySinceUtc;
  final Value<DateTime?> activityCheckedAtUtc;
  final Value<DateTime?> activityValidUntilUtc;
  final Value<DateTime> cachedAtUtc;
  final Value<int> rowid;
  const PublicVolcanoesCompanion({
    this.id = const Value.absent(),
    this.sourceKey = const Value.absent(),
    this.name = const Value.absent(),
    this.dataMode = const Value.absent(),
    this.coordsVerified = const Value.absent(),
    this.latitude = const Value.absent(),
    this.longitude = const Value.absent(),
    this.latestLevelRaw = const Value.absent(),
    this.activitySinceUtc = const Value.absent(),
    this.activityCheckedAtUtc = const Value.absent(),
    this.activityValidUntilUtc = const Value.absent(),
    this.cachedAtUtc = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PublicVolcanoesCompanion.insert({
    required String id,
    required String sourceKey,
    required String name,
    required String dataMode,
    this.coordsVerified = const Value.absent(),
    this.latitude = const Value.absent(),
    this.longitude = const Value.absent(),
    this.latestLevelRaw = const Value.absent(),
    this.activitySinceUtc = const Value.absent(),
    this.activityCheckedAtUtc = const Value.absent(),
    this.activityValidUntilUtc = const Value.absent(),
    required DateTime cachedAtUtc,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       sourceKey = Value(sourceKey),
       name = Value(name),
       dataMode = Value(dataMode),
       cachedAtUtc = Value(cachedAtUtc);
  static Insertable<PublicVolcanoRow> custom({
    Expression<String>? id,
    Expression<String>? sourceKey,
    Expression<String>? name,
    Expression<String>? dataMode,
    Expression<bool>? coordsVerified,
    Expression<double>? latitude,
    Expression<double>? longitude,
    Expression<String>? latestLevelRaw,
    Expression<DateTime>? activitySinceUtc,
    Expression<DateTime>? activityCheckedAtUtc,
    Expression<DateTime>? activityValidUntilUtc,
    Expression<DateTime>? cachedAtUtc,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (sourceKey != null) 'source_key': sourceKey,
      if (name != null) 'name': name,
      if (dataMode != null) 'data_mode': dataMode,
      if (coordsVerified != null) 'coords_verified': coordsVerified,
      if (latitude != null) 'latitude': latitude,
      if (longitude != null) 'longitude': longitude,
      if (latestLevelRaw != null) 'latest_level_raw': latestLevelRaw,
      if (activitySinceUtc != null) 'activity_since_utc': activitySinceUtc,
      if (activityCheckedAtUtc != null)
        'activity_checked_at_utc': activityCheckedAtUtc,
      if (activityValidUntilUtc != null)
        'activity_valid_until_utc': activityValidUntilUtc,
      if (cachedAtUtc != null) 'cached_at_utc': cachedAtUtc,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PublicVolcanoesCompanion copyWith({
    Value<String>? id,
    Value<String>? sourceKey,
    Value<String>? name,
    Value<String>? dataMode,
    Value<bool>? coordsVerified,
    Value<double?>? latitude,
    Value<double?>? longitude,
    Value<String?>? latestLevelRaw,
    Value<DateTime?>? activitySinceUtc,
    Value<DateTime?>? activityCheckedAtUtc,
    Value<DateTime?>? activityValidUntilUtc,
    Value<DateTime>? cachedAtUtc,
    Value<int>? rowid,
  }) {
    return PublicVolcanoesCompanion(
      id: id ?? this.id,
      sourceKey: sourceKey ?? this.sourceKey,
      name: name ?? this.name,
      dataMode: dataMode ?? this.dataMode,
      coordsVerified: coordsVerified ?? this.coordsVerified,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      latestLevelRaw: latestLevelRaw ?? this.latestLevelRaw,
      activitySinceUtc: activitySinceUtc ?? this.activitySinceUtc,
      activityCheckedAtUtc: activityCheckedAtUtc ?? this.activityCheckedAtUtc,
      activityValidUntilUtc:
          activityValidUntilUtc ?? this.activityValidUntilUtc,
      cachedAtUtc: cachedAtUtc ?? this.cachedAtUtc,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (sourceKey.present) {
      map['source_key'] = Variable<String>(sourceKey.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (dataMode.present) {
      map['data_mode'] = Variable<String>(dataMode.value);
    }
    if (coordsVerified.present) {
      map['coords_verified'] = Variable<bool>(coordsVerified.value);
    }
    if (latitude.present) {
      map['latitude'] = Variable<double>(latitude.value);
    }
    if (longitude.present) {
      map['longitude'] = Variable<double>(longitude.value);
    }
    if (latestLevelRaw.present) {
      map['latest_level_raw'] = Variable<String>(latestLevelRaw.value);
    }
    if (activitySinceUtc.present) {
      map['activity_since_utc'] = Variable<DateTime>(activitySinceUtc.value);
    }
    if (activityCheckedAtUtc.present) {
      map['activity_checked_at_utc'] = Variable<DateTime>(
        activityCheckedAtUtc.value,
      );
    }
    if (activityValidUntilUtc.present) {
      map['activity_valid_until_utc'] = Variable<DateTime>(
        activityValidUntilUtc.value,
      );
    }
    if (cachedAtUtc.present) {
      map['cached_at_utc'] = Variable<DateTime>(cachedAtUtc.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PublicVolcanoesCompanion(')
          ..write('id: $id, ')
          ..write('sourceKey: $sourceKey, ')
          ..write('name: $name, ')
          ..write('dataMode: $dataMode, ')
          ..write('coordsVerified: $coordsVerified, ')
          ..write('latitude: $latitude, ')
          ..write('longitude: $longitude, ')
          ..write('latestLevelRaw: $latestLevelRaw, ')
          ..write('activitySinceUtc: $activitySinceUtc, ')
          ..write('activityCheckedAtUtc: $activityCheckedAtUtc, ')
          ..write('activityValidUntilUtc: $activityValidUntilUtc, ')
          ..write('cachedAtUtc: $cachedAtUtc, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $PublicReportsTable extends PublicReports
    with TableInfo<$PublicReportsTable, PublicReport> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PublicReportsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _volcanoIdMeta = const VerificationMeta(
    'volcanoId',
  );
  @override
  late final GeneratedColumn<String> volcanoId = GeneratedColumn<String>(
    'volcano_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _volcanoNameMeta = const VerificationMeta(
    'volcanoName',
  );
  @override
  late final GeneratedColumn<String> volcanoName = GeneratedColumn<String>(
    'volcano_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _versionSeqMeta = const VerificationMeta(
    'versionSeq',
  );
  @override
  late final GeneratedColumn<int> versionSeq = GeneratedColumn<int>(
    'version_seq',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _levelRawMeta = const VerificationMeta(
    'levelRaw',
  );
  @override
  late final GeneratedColumn<String> levelRaw = GeneratedColumn<String>(
    'level_raw',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _recommendationRawMeta = const VerificationMeta(
    'recommendationRaw',
  );
  @override
  late final GeneratedColumn<String> recommendationRaw =
      GeneratedColumn<String>(
        'recommendation_raw',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _visualObservationMeta = const VerificationMeta(
    'visualObservation',
  );
  @override
  late final GeneratedColumn<String> visualObservation =
      GeneratedColumn<String>(
        'visual_observation',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _seismicObservationsJsonMeta =
      const VerificationMeta('seismicObservationsJson');
  @override
  late final GeneratedColumn<String> seismicObservationsJson =
      GeneratedColumn<String>(
        'seismic_observations_json',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _sourceLabelMeta = const VerificationMeta(
    'sourceLabel',
  );
  @override
  late final GeneratedColumn<String> sourceLabel = GeneratedColumn<String>(
    'source_label',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _freshnessMeta = const VerificationMeta(
    'freshness',
  );
  @override
  late final GeneratedColumn<String> freshness = GeneratedColumn<String>(
    'freshness',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _isCurrentMeta = const VerificationMeta(
    'isCurrent',
  );
  @override
  late final GeneratedColumn<bool> isCurrent = GeneratedColumn<bool>(
    'is_current',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_current" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  static const VerificationMeta _dataModeMeta = const VerificationMeta(
    'dataMode',
  );
  @override
  late final GeneratedColumn<String> dataMode = GeneratedColumn<String>(
    'data_mode',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _issuedAtUtcMeta = const VerificationMeta(
    'issuedAtUtc',
  );
  @override
  late final GeneratedColumn<DateTime> issuedAtUtc = GeneratedColumn<DateTime>(
    'issued_at_utc',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _updatedAtUtcMeta = const VerificationMeta(
    'updatedAtUtc',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAtUtc = GeneratedColumn<DateTime>(
    'updated_at_utc',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _fetchedAtUtcMeta = const VerificationMeta(
    'fetchedAtUtc',
  );
  @override
  late final GeneratedColumn<DateTime> fetchedAtUtc = GeneratedColumn<DateTime>(
    'fetched_at_utc',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _officialUrlMeta = const VerificationMeta(
    'officialUrl',
  );
  @override
  late final GeneratedColumn<String> officialUrl = GeneratedColumn<String>(
    'official_url',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    volcanoId,
    volcanoName,
    versionSeq,
    title,
    levelRaw,
    recommendationRaw,
    visualObservation,
    seismicObservationsJson,
    sourceLabel,
    freshness,
    isCurrent,
    dataMode,
    issuedAtUtc,
    updatedAtUtc,
    fetchedAtUtc,
    officialUrl,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'public_reports';
  @override
  VerificationContext validateIntegrity(
    Insertable<PublicReport> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('volcano_id')) {
      context.handle(
        _volcanoIdMeta,
        volcanoId.isAcceptableOrUnknown(data['volcano_id']!, _volcanoIdMeta),
      );
    } else if (isInserting) {
      context.missing(_volcanoIdMeta);
    }
    if (data.containsKey('volcano_name')) {
      context.handle(
        _volcanoNameMeta,
        volcanoName.isAcceptableOrUnknown(
          data['volcano_name']!,
          _volcanoNameMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_volcanoNameMeta);
    }
    if (data.containsKey('version_seq')) {
      context.handle(
        _versionSeqMeta,
        versionSeq.isAcceptableOrUnknown(data['version_seq']!, _versionSeqMeta),
      );
    } else if (isInserting) {
      context.missing(_versionSeqMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    }
    if (data.containsKey('level_raw')) {
      context.handle(
        _levelRawMeta,
        levelRaw.isAcceptableOrUnknown(data['level_raw']!, _levelRawMeta),
      );
    }
    if (data.containsKey('recommendation_raw')) {
      context.handle(
        _recommendationRawMeta,
        recommendationRaw.isAcceptableOrUnknown(
          data['recommendation_raw']!,
          _recommendationRawMeta,
        ),
      );
    }
    if (data.containsKey('visual_observation')) {
      context.handle(
        _visualObservationMeta,
        visualObservation.isAcceptableOrUnknown(
          data['visual_observation']!,
          _visualObservationMeta,
        ),
      );
    }
    if (data.containsKey('seismic_observations_json')) {
      context.handle(
        _seismicObservationsJsonMeta,
        seismicObservationsJson.isAcceptableOrUnknown(
          data['seismic_observations_json']!,
          _seismicObservationsJsonMeta,
        ),
      );
    }
    if (data.containsKey('source_label')) {
      context.handle(
        _sourceLabelMeta,
        sourceLabel.isAcceptableOrUnknown(
          data['source_label']!,
          _sourceLabelMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_sourceLabelMeta);
    }
    if (data.containsKey('freshness')) {
      context.handle(
        _freshnessMeta,
        freshness.isAcceptableOrUnknown(data['freshness']!, _freshnessMeta),
      );
    } else if (isInserting) {
      context.missing(_freshnessMeta);
    }
    if (data.containsKey('is_current')) {
      context.handle(
        _isCurrentMeta,
        isCurrent.isAcceptableOrUnknown(data['is_current']!, _isCurrentMeta),
      );
    }
    if (data.containsKey('data_mode')) {
      context.handle(
        _dataModeMeta,
        dataMode.isAcceptableOrUnknown(data['data_mode']!, _dataModeMeta),
      );
    } else if (isInserting) {
      context.missing(_dataModeMeta);
    }
    if (data.containsKey('issued_at_utc')) {
      context.handle(
        _issuedAtUtcMeta,
        issuedAtUtc.isAcceptableOrUnknown(
          data['issued_at_utc']!,
          _issuedAtUtcMeta,
        ),
      );
    }
    if (data.containsKey('updated_at_utc')) {
      context.handle(
        _updatedAtUtcMeta,
        updatedAtUtc.isAcceptableOrUnknown(
          data['updated_at_utc']!,
          _updatedAtUtcMeta,
        ),
      );
    }
    if (data.containsKey('fetched_at_utc')) {
      context.handle(
        _fetchedAtUtcMeta,
        fetchedAtUtc.isAcceptableOrUnknown(
          data['fetched_at_utc']!,
          _fetchedAtUtcMeta,
        ),
      );
    }
    if (data.containsKey('official_url')) {
      context.handle(
        _officialUrlMeta,
        officialUrl.isAcceptableOrUnknown(
          data['official_url']!,
          _officialUrlMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  PublicReport map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PublicReport(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      volcanoId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}volcano_id'],
      )!,
      volcanoName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}volcano_name'],
      )!,
      versionSeq: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}version_seq'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      ),
      levelRaw: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}level_raw'],
      ),
      recommendationRaw: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}recommendation_raw'],
      ),
      visualObservation: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}visual_observation'],
      ),
      seismicObservationsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}seismic_observations_json'],
      ),
      sourceLabel: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source_label'],
      )!,
      freshness: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}freshness'],
      )!,
      isCurrent: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_current'],
      )!,
      dataMode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}data_mode'],
      )!,
      issuedAtUtc: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}issued_at_utc'],
      ),
      updatedAtUtc: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at_utc'],
      ),
      fetchedAtUtc: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}fetched_at_utc'],
      ),
      officialUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}official_url'],
      ),
    );
  }

  @override
  $PublicReportsTable createAlias(String alias) {
    return $PublicReportsTable(attachedDatabase, alias);
  }
}

class PublicReport extends DataClass implements Insertable<PublicReport> {
  final String id;
  final String volcanoId;
  final String volcanoName;
  final int versionSeq;
  final String? title;
  final String? levelRaw;
  final String? recommendationRaw;
  final String? visualObservation;
  final String? seismicObservationsJson;
  final String sourceLabel;
  final String freshness;
  final bool isCurrent;
  final String dataMode;
  final DateTime? issuedAtUtc;
  final DateTime? updatedAtUtc;
  final DateTime? fetchedAtUtc;
  final String? officialUrl;
  const PublicReport({
    required this.id,
    required this.volcanoId,
    required this.volcanoName,
    required this.versionSeq,
    this.title,
    this.levelRaw,
    this.recommendationRaw,
    this.visualObservation,
    this.seismicObservationsJson,
    required this.sourceLabel,
    required this.freshness,
    required this.isCurrent,
    required this.dataMode,
    this.issuedAtUtc,
    this.updatedAtUtc,
    this.fetchedAtUtc,
    this.officialUrl,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['volcano_id'] = Variable<String>(volcanoId);
    map['volcano_name'] = Variable<String>(volcanoName);
    map['version_seq'] = Variable<int>(versionSeq);
    if (!nullToAbsent || title != null) {
      map['title'] = Variable<String>(title);
    }
    if (!nullToAbsent || levelRaw != null) {
      map['level_raw'] = Variable<String>(levelRaw);
    }
    if (!nullToAbsent || recommendationRaw != null) {
      map['recommendation_raw'] = Variable<String>(recommendationRaw);
    }
    if (!nullToAbsent || visualObservation != null) {
      map['visual_observation'] = Variable<String>(visualObservation);
    }
    if (!nullToAbsent || seismicObservationsJson != null) {
      map['seismic_observations_json'] = Variable<String>(
        seismicObservationsJson,
      );
    }
    map['source_label'] = Variable<String>(sourceLabel);
    map['freshness'] = Variable<String>(freshness);
    map['is_current'] = Variable<bool>(isCurrent);
    map['data_mode'] = Variable<String>(dataMode);
    if (!nullToAbsent || issuedAtUtc != null) {
      map['issued_at_utc'] = Variable<DateTime>(issuedAtUtc);
    }
    if (!nullToAbsent || updatedAtUtc != null) {
      map['updated_at_utc'] = Variable<DateTime>(updatedAtUtc);
    }
    if (!nullToAbsent || fetchedAtUtc != null) {
      map['fetched_at_utc'] = Variable<DateTime>(fetchedAtUtc);
    }
    if (!nullToAbsent || officialUrl != null) {
      map['official_url'] = Variable<String>(officialUrl);
    }
    return map;
  }

  PublicReportsCompanion toCompanion(bool nullToAbsent) {
    return PublicReportsCompanion(
      id: Value(id),
      volcanoId: Value(volcanoId),
      volcanoName: Value(volcanoName),
      versionSeq: Value(versionSeq),
      title: title == null && nullToAbsent
          ? const Value.absent()
          : Value(title),
      levelRaw: levelRaw == null && nullToAbsent
          ? const Value.absent()
          : Value(levelRaw),
      recommendationRaw: recommendationRaw == null && nullToAbsent
          ? const Value.absent()
          : Value(recommendationRaw),
      visualObservation: visualObservation == null && nullToAbsent
          ? const Value.absent()
          : Value(visualObservation),
      seismicObservationsJson: seismicObservationsJson == null && nullToAbsent
          ? const Value.absent()
          : Value(seismicObservationsJson),
      sourceLabel: Value(sourceLabel),
      freshness: Value(freshness),
      isCurrent: Value(isCurrent),
      dataMode: Value(dataMode),
      issuedAtUtc: issuedAtUtc == null && nullToAbsent
          ? const Value.absent()
          : Value(issuedAtUtc),
      updatedAtUtc: updatedAtUtc == null && nullToAbsent
          ? const Value.absent()
          : Value(updatedAtUtc),
      fetchedAtUtc: fetchedAtUtc == null && nullToAbsent
          ? const Value.absent()
          : Value(fetchedAtUtc),
      officialUrl: officialUrl == null && nullToAbsent
          ? const Value.absent()
          : Value(officialUrl),
    );
  }

  factory PublicReport.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PublicReport(
      id: serializer.fromJson<String>(json['id']),
      volcanoId: serializer.fromJson<String>(json['volcanoId']),
      volcanoName: serializer.fromJson<String>(json['volcanoName']),
      versionSeq: serializer.fromJson<int>(json['versionSeq']),
      title: serializer.fromJson<String?>(json['title']),
      levelRaw: serializer.fromJson<String?>(json['levelRaw']),
      recommendationRaw: serializer.fromJson<String?>(
        json['recommendationRaw'],
      ),
      visualObservation: serializer.fromJson<String?>(
        json['visualObservation'],
      ),
      seismicObservationsJson: serializer.fromJson<String?>(
        json['seismicObservationsJson'],
      ),
      sourceLabel: serializer.fromJson<String>(json['sourceLabel']),
      freshness: serializer.fromJson<String>(json['freshness']),
      isCurrent: serializer.fromJson<bool>(json['isCurrent']),
      dataMode: serializer.fromJson<String>(json['dataMode']),
      issuedAtUtc: serializer.fromJson<DateTime?>(json['issuedAtUtc']),
      updatedAtUtc: serializer.fromJson<DateTime?>(json['updatedAtUtc']),
      fetchedAtUtc: serializer.fromJson<DateTime?>(json['fetchedAtUtc']),
      officialUrl: serializer.fromJson<String?>(json['officialUrl']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'volcanoId': serializer.toJson<String>(volcanoId),
      'volcanoName': serializer.toJson<String>(volcanoName),
      'versionSeq': serializer.toJson<int>(versionSeq),
      'title': serializer.toJson<String?>(title),
      'levelRaw': serializer.toJson<String?>(levelRaw),
      'recommendationRaw': serializer.toJson<String?>(recommendationRaw),
      'visualObservation': serializer.toJson<String?>(visualObservation),
      'seismicObservationsJson': serializer.toJson<String?>(
        seismicObservationsJson,
      ),
      'sourceLabel': serializer.toJson<String>(sourceLabel),
      'freshness': serializer.toJson<String>(freshness),
      'isCurrent': serializer.toJson<bool>(isCurrent),
      'dataMode': serializer.toJson<String>(dataMode),
      'issuedAtUtc': serializer.toJson<DateTime?>(issuedAtUtc),
      'updatedAtUtc': serializer.toJson<DateTime?>(updatedAtUtc),
      'fetchedAtUtc': serializer.toJson<DateTime?>(fetchedAtUtc),
      'officialUrl': serializer.toJson<String?>(officialUrl),
    };
  }

  PublicReport copyWith({
    String? id,
    String? volcanoId,
    String? volcanoName,
    int? versionSeq,
    Value<String?> title = const Value.absent(),
    Value<String?> levelRaw = const Value.absent(),
    Value<String?> recommendationRaw = const Value.absent(),
    Value<String?> visualObservation = const Value.absent(),
    Value<String?> seismicObservationsJson = const Value.absent(),
    String? sourceLabel,
    String? freshness,
    bool? isCurrent,
    String? dataMode,
    Value<DateTime?> issuedAtUtc = const Value.absent(),
    Value<DateTime?> updatedAtUtc = const Value.absent(),
    Value<DateTime?> fetchedAtUtc = const Value.absent(),
    Value<String?> officialUrl = const Value.absent(),
  }) => PublicReport(
    id: id ?? this.id,
    volcanoId: volcanoId ?? this.volcanoId,
    volcanoName: volcanoName ?? this.volcanoName,
    versionSeq: versionSeq ?? this.versionSeq,
    title: title.present ? title.value : this.title,
    levelRaw: levelRaw.present ? levelRaw.value : this.levelRaw,
    recommendationRaw: recommendationRaw.present
        ? recommendationRaw.value
        : this.recommendationRaw,
    visualObservation: visualObservation.present
        ? visualObservation.value
        : this.visualObservation,
    seismicObservationsJson: seismicObservationsJson.present
        ? seismicObservationsJson.value
        : this.seismicObservationsJson,
    sourceLabel: sourceLabel ?? this.sourceLabel,
    freshness: freshness ?? this.freshness,
    isCurrent: isCurrent ?? this.isCurrent,
    dataMode: dataMode ?? this.dataMode,
    issuedAtUtc: issuedAtUtc.present ? issuedAtUtc.value : this.issuedAtUtc,
    updatedAtUtc: updatedAtUtc.present ? updatedAtUtc.value : this.updatedAtUtc,
    fetchedAtUtc: fetchedAtUtc.present ? fetchedAtUtc.value : this.fetchedAtUtc,
    officialUrl: officialUrl.present ? officialUrl.value : this.officialUrl,
  );
  PublicReport copyWithCompanion(PublicReportsCompanion data) {
    return PublicReport(
      id: data.id.present ? data.id.value : this.id,
      volcanoId: data.volcanoId.present ? data.volcanoId.value : this.volcanoId,
      volcanoName: data.volcanoName.present
          ? data.volcanoName.value
          : this.volcanoName,
      versionSeq: data.versionSeq.present
          ? data.versionSeq.value
          : this.versionSeq,
      title: data.title.present ? data.title.value : this.title,
      levelRaw: data.levelRaw.present ? data.levelRaw.value : this.levelRaw,
      recommendationRaw: data.recommendationRaw.present
          ? data.recommendationRaw.value
          : this.recommendationRaw,
      visualObservation: data.visualObservation.present
          ? data.visualObservation.value
          : this.visualObservation,
      seismicObservationsJson: data.seismicObservationsJson.present
          ? data.seismicObservationsJson.value
          : this.seismicObservationsJson,
      sourceLabel: data.sourceLabel.present
          ? data.sourceLabel.value
          : this.sourceLabel,
      freshness: data.freshness.present ? data.freshness.value : this.freshness,
      isCurrent: data.isCurrent.present ? data.isCurrent.value : this.isCurrent,
      dataMode: data.dataMode.present ? data.dataMode.value : this.dataMode,
      issuedAtUtc: data.issuedAtUtc.present
          ? data.issuedAtUtc.value
          : this.issuedAtUtc,
      updatedAtUtc: data.updatedAtUtc.present
          ? data.updatedAtUtc.value
          : this.updatedAtUtc,
      fetchedAtUtc: data.fetchedAtUtc.present
          ? data.fetchedAtUtc.value
          : this.fetchedAtUtc,
      officialUrl: data.officialUrl.present
          ? data.officialUrl.value
          : this.officialUrl,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PublicReport(')
          ..write('id: $id, ')
          ..write('volcanoId: $volcanoId, ')
          ..write('volcanoName: $volcanoName, ')
          ..write('versionSeq: $versionSeq, ')
          ..write('title: $title, ')
          ..write('levelRaw: $levelRaw, ')
          ..write('recommendationRaw: $recommendationRaw, ')
          ..write('visualObservation: $visualObservation, ')
          ..write('seismicObservationsJson: $seismicObservationsJson, ')
          ..write('sourceLabel: $sourceLabel, ')
          ..write('freshness: $freshness, ')
          ..write('isCurrent: $isCurrent, ')
          ..write('dataMode: $dataMode, ')
          ..write('issuedAtUtc: $issuedAtUtc, ')
          ..write('updatedAtUtc: $updatedAtUtc, ')
          ..write('fetchedAtUtc: $fetchedAtUtc, ')
          ..write('officialUrl: $officialUrl')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    volcanoId,
    volcanoName,
    versionSeq,
    title,
    levelRaw,
    recommendationRaw,
    visualObservation,
    seismicObservationsJson,
    sourceLabel,
    freshness,
    isCurrent,
    dataMode,
    issuedAtUtc,
    updatedAtUtc,
    fetchedAtUtc,
    officialUrl,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PublicReport &&
          other.id == this.id &&
          other.volcanoId == this.volcanoId &&
          other.volcanoName == this.volcanoName &&
          other.versionSeq == this.versionSeq &&
          other.title == this.title &&
          other.levelRaw == this.levelRaw &&
          other.recommendationRaw == this.recommendationRaw &&
          other.visualObservation == this.visualObservation &&
          other.seismicObservationsJson == this.seismicObservationsJson &&
          other.sourceLabel == this.sourceLabel &&
          other.freshness == this.freshness &&
          other.isCurrent == this.isCurrent &&
          other.dataMode == this.dataMode &&
          other.issuedAtUtc == this.issuedAtUtc &&
          other.updatedAtUtc == this.updatedAtUtc &&
          other.fetchedAtUtc == this.fetchedAtUtc &&
          other.officialUrl == this.officialUrl);
}

class PublicReportsCompanion extends UpdateCompanion<PublicReport> {
  final Value<String> id;
  final Value<String> volcanoId;
  final Value<String> volcanoName;
  final Value<int> versionSeq;
  final Value<String?> title;
  final Value<String?> levelRaw;
  final Value<String?> recommendationRaw;
  final Value<String?> visualObservation;
  final Value<String?> seismicObservationsJson;
  final Value<String> sourceLabel;
  final Value<String> freshness;
  final Value<bool> isCurrent;
  final Value<String> dataMode;
  final Value<DateTime?> issuedAtUtc;
  final Value<DateTime?> updatedAtUtc;
  final Value<DateTime?> fetchedAtUtc;
  final Value<String?> officialUrl;
  final Value<int> rowid;
  const PublicReportsCompanion({
    this.id = const Value.absent(),
    this.volcanoId = const Value.absent(),
    this.volcanoName = const Value.absent(),
    this.versionSeq = const Value.absent(),
    this.title = const Value.absent(),
    this.levelRaw = const Value.absent(),
    this.recommendationRaw = const Value.absent(),
    this.visualObservation = const Value.absent(),
    this.seismicObservationsJson = const Value.absent(),
    this.sourceLabel = const Value.absent(),
    this.freshness = const Value.absent(),
    this.isCurrent = const Value.absent(),
    this.dataMode = const Value.absent(),
    this.issuedAtUtc = const Value.absent(),
    this.updatedAtUtc = const Value.absent(),
    this.fetchedAtUtc = const Value.absent(),
    this.officialUrl = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PublicReportsCompanion.insert({
    required String id,
    required String volcanoId,
    required String volcanoName,
    required int versionSeq,
    this.title = const Value.absent(),
    this.levelRaw = const Value.absent(),
    this.recommendationRaw = const Value.absent(),
    this.visualObservation = const Value.absent(),
    this.seismicObservationsJson = const Value.absent(),
    required String sourceLabel,
    required String freshness,
    this.isCurrent = const Value.absent(),
    required String dataMode,
    this.issuedAtUtc = const Value.absent(),
    this.updatedAtUtc = const Value.absent(),
    this.fetchedAtUtc = const Value.absent(),
    this.officialUrl = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       volcanoId = Value(volcanoId),
       volcanoName = Value(volcanoName),
       versionSeq = Value(versionSeq),
       sourceLabel = Value(sourceLabel),
       freshness = Value(freshness),
       dataMode = Value(dataMode);
  static Insertable<PublicReport> custom({
    Expression<String>? id,
    Expression<String>? volcanoId,
    Expression<String>? volcanoName,
    Expression<int>? versionSeq,
    Expression<String>? title,
    Expression<String>? levelRaw,
    Expression<String>? recommendationRaw,
    Expression<String>? visualObservation,
    Expression<String>? seismicObservationsJson,
    Expression<String>? sourceLabel,
    Expression<String>? freshness,
    Expression<bool>? isCurrent,
    Expression<String>? dataMode,
    Expression<DateTime>? issuedAtUtc,
    Expression<DateTime>? updatedAtUtc,
    Expression<DateTime>? fetchedAtUtc,
    Expression<String>? officialUrl,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (volcanoId != null) 'volcano_id': volcanoId,
      if (volcanoName != null) 'volcano_name': volcanoName,
      if (versionSeq != null) 'version_seq': versionSeq,
      if (title != null) 'title': title,
      if (levelRaw != null) 'level_raw': levelRaw,
      if (recommendationRaw != null) 'recommendation_raw': recommendationRaw,
      if (visualObservation != null) 'visual_observation': visualObservation,
      if (seismicObservationsJson != null)
        'seismic_observations_json': seismicObservationsJson,
      if (sourceLabel != null) 'source_label': sourceLabel,
      if (freshness != null) 'freshness': freshness,
      if (isCurrent != null) 'is_current': isCurrent,
      if (dataMode != null) 'data_mode': dataMode,
      if (issuedAtUtc != null) 'issued_at_utc': issuedAtUtc,
      if (updatedAtUtc != null) 'updated_at_utc': updatedAtUtc,
      if (fetchedAtUtc != null) 'fetched_at_utc': fetchedAtUtc,
      if (officialUrl != null) 'official_url': officialUrl,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PublicReportsCompanion copyWith({
    Value<String>? id,
    Value<String>? volcanoId,
    Value<String>? volcanoName,
    Value<int>? versionSeq,
    Value<String?>? title,
    Value<String?>? levelRaw,
    Value<String?>? recommendationRaw,
    Value<String?>? visualObservation,
    Value<String?>? seismicObservationsJson,
    Value<String>? sourceLabel,
    Value<String>? freshness,
    Value<bool>? isCurrent,
    Value<String>? dataMode,
    Value<DateTime?>? issuedAtUtc,
    Value<DateTime?>? updatedAtUtc,
    Value<DateTime?>? fetchedAtUtc,
    Value<String?>? officialUrl,
    Value<int>? rowid,
  }) {
    return PublicReportsCompanion(
      id: id ?? this.id,
      volcanoId: volcanoId ?? this.volcanoId,
      volcanoName: volcanoName ?? this.volcanoName,
      versionSeq: versionSeq ?? this.versionSeq,
      title: title ?? this.title,
      levelRaw: levelRaw ?? this.levelRaw,
      recommendationRaw: recommendationRaw ?? this.recommendationRaw,
      visualObservation: visualObservation ?? this.visualObservation,
      seismicObservationsJson:
          seismicObservationsJson ?? this.seismicObservationsJson,
      sourceLabel: sourceLabel ?? this.sourceLabel,
      freshness: freshness ?? this.freshness,
      isCurrent: isCurrent ?? this.isCurrent,
      dataMode: dataMode ?? this.dataMode,
      issuedAtUtc: issuedAtUtc ?? this.issuedAtUtc,
      updatedAtUtc: updatedAtUtc ?? this.updatedAtUtc,
      fetchedAtUtc: fetchedAtUtc ?? this.fetchedAtUtc,
      officialUrl: officialUrl ?? this.officialUrl,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (volcanoId.present) {
      map['volcano_id'] = Variable<String>(volcanoId.value);
    }
    if (volcanoName.present) {
      map['volcano_name'] = Variable<String>(volcanoName.value);
    }
    if (versionSeq.present) {
      map['version_seq'] = Variable<int>(versionSeq.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (levelRaw.present) {
      map['level_raw'] = Variable<String>(levelRaw.value);
    }
    if (recommendationRaw.present) {
      map['recommendation_raw'] = Variable<String>(recommendationRaw.value);
    }
    if (visualObservation.present) {
      map['visual_observation'] = Variable<String>(visualObservation.value);
    }
    if (seismicObservationsJson.present) {
      map['seismic_observations_json'] = Variable<String>(
        seismicObservationsJson.value,
      );
    }
    if (sourceLabel.present) {
      map['source_label'] = Variable<String>(sourceLabel.value);
    }
    if (freshness.present) {
      map['freshness'] = Variable<String>(freshness.value);
    }
    if (isCurrent.present) {
      map['is_current'] = Variable<bool>(isCurrent.value);
    }
    if (dataMode.present) {
      map['data_mode'] = Variable<String>(dataMode.value);
    }
    if (issuedAtUtc.present) {
      map['issued_at_utc'] = Variable<DateTime>(issuedAtUtc.value);
    }
    if (updatedAtUtc.present) {
      map['updated_at_utc'] = Variable<DateTime>(updatedAtUtc.value);
    }
    if (fetchedAtUtc.present) {
      map['fetched_at_utc'] = Variable<DateTime>(fetchedAtUtc.value);
    }
    if (officialUrl.present) {
      map['official_url'] = Variable<String>(officialUrl.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PublicReportsCompanion(')
          ..write('id: $id, ')
          ..write('volcanoId: $volcanoId, ')
          ..write('volcanoName: $volcanoName, ')
          ..write('versionSeq: $versionSeq, ')
          ..write('title: $title, ')
          ..write('levelRaw: $levelRaw, ')
          ..write('recommendationRaw: $recommendationRaw, ')
          ..write('visualObservation: $visualObservation, ')
          ..write('seismicObservationsJson: $seismicObservationsJson, ')
          ..write('sourceLabel: $sourceLabel, ')
          ..write('freshness: $freshness, ')
          ..write('isCurrent: $isCurrent, ')
          ..write('dataMode: $dataMode, ')
          ..write('issuedAtUtc: $issuedAtUtc, ')
          ..write('updatedAtUtc: $updatedAtUtc, ')
          ..write('fetchedAtUtc: $fetchedAtUtc, ')
          ..write('officialUrl: $officialUrl, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $PublicGuidesTable extends PublicGuides
    with TableInfo<$PublicGuidesTable, PublicGuide> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PublicGuidesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _summaryMeta = const VerificationMeta(
    'summary',
  );
  @override
  late final GeneratedColumn<String> summary = GeneratedColumn<String>(
    'summary',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _bodyMeta = const VerificationMeta('body');
  @override
  late final GeneratedColumn<String> body = GeneratedColumn<String>(
    'body',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sourceLabelMeta = const VerificationMeta(
    'sourceLabel',
  );
  @override
  late final GeneratedColumn<String> sourceLabel = GeneratedColumn<String>(
    'source_label',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _verifiedAtUtcMeta = const VerificationMeta(
    'verifiedAtUtc',
  );
  @override
  late final GeneratedColumn<DateTime> verifiedAtUtc =
      GeneratedColumn<DateTime>(
        'verified_at_utc',
        aliasedName,
        false,
        type: DriftSqlType.dateTime,
        requiredDuringInsert: true,
      );
  static const VerificationMeta _dataModeMeta = const VerificationMeta(
    'dataMode',
  );
  @override
  late final GeneratedColumn<String> dataMode = GeneratedColumn<String>(
    'data_mode',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _publicContactPhoneMeta =
      const VerificationMeta('publicContactPhone');
  @override
  late final GeneratedColumn<String> publicContactPhone =
      GeneratedColumn<String>(
        'public_contact_phone',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    title,
    summary,
    body,
    sourceLabel,
    verifiedAtUtc,
    dataMode,
    publicContactPhone,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'public_guides';
  @override
  VerificationContext validateIntegrity(
    Insertable<PublicGuide> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('summary')) {
      context.handle(
        _summaryMeta,
        summary.isAcceptableOrUnknown(data['summary']!, _summaryMeta),
      );
    } else if (isInserting) {
      context.missing(_summaryMeta);
    }
    if (data.containsKey('body')) {
      context.handle(
        _bodyMeta,
        body.isAcceptableOrUnknown(data['body']!, _bodyMeta),
      );
    } else if (isInserting) {
      context.missing(_bodyMeta);
    }
    if (data.containsKey('source_label')) {
      context.handle(
        _sourceLabelMeta,
        sourceLabel.isAcceptableOrUnknown(
          data['source_label']!,
          _sourceLabelMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_sourceLabelMeta);
    }
    if (data.containsKey('verified_at_utc')) {
      context.handle(
        _verifiedAtUtcMeta,
        verifiedAtUtc.isAcceptableOrUnknown(
          data['verified_at_utc']!,
          _verifiedAtUtcMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_verifiedAtUtcMeta);
    }
    if (data.containsKey('data_mode')) {
      context.handle(
        _dataModeMeta,
        dataMode.isAcceptableOrUnknown(data['data_mode']!, _dataModeMeta),
      );
    } else if (isInserting) {
      context.missing(_dataModeMeta);
    }
    if (data.containsKey('public_contact_phone')) {
      context.handle(
        _publicContactPhoneMeta,
        publicContactPhone.isAcceptableOrUnknown(
          data['public_contact_phone']!,
          _publicContactPhoneMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  PublicGuide map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PublicGuide(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      summary: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}summary'],
      )!,
      body: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}body'],
      )!,
      sourceLabel: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source_label'],
      )!,
      verifiedAtUtc: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}verified_at_utc'],
      )!,
      dataMode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}data_mode'],
      )!,
      publicContactPhone: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}public_contact_phone'],
      ),
    );
  }

  @override
  $PublicGuidesTable createAlias(String alias) {
    return $PublicGuidesTable(attachedDatabase, alias);
  }
}

class PublicGuide extends DataClass implements Insertable<PublicGuide> {
  final String id;
  final String title;
  final String summary;
  final String body;
  final String sourceLabel;
  final DateTime verifiedAtUtc;
  final String dataMode;
  final String? publicContactPhone;
  const PublicGuide({
    required this.id,
    required this.title,
    required this.summary,
    required this.body,
    required this.sourceLabel,
    required this.verifiedAtUtc,
    required this.dataMode,
    this.publicContactPhone,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['title'] = Variable<String>(title);
    map['summary'] = Variable<String>(summary);
    map['body'] = Variable<String>(body);
    map['source_label'] = Variable<String>(sourceLabel);
    map['verified_at_utc'] = Variable<DateTime>(verifiedAtUtc);
    map['data_mode'] = Variable<String>(dataMode);
    if (!nullToAbsent || publicContactPhone != null) {
      map['public_contact_phone'] = Variable<String>(publicContactPhone);
    }
    return map;
  }

  PublicGuidesCompanion toCompanion(bool nullToAbsent) {
    return PublicGuidesCompanion(
      id: Value(id),
      title: Value(title),
      summary: Value(summary),
      body: Value(body),
      sourceLabel: Value(sourceLabel),
      verifiedAtUtc: Value(verifiedAtUtc),
      dataMode: Value(dataMode),
      publicContactPhone: publicContactPhone == null && nullToAbsent
          ? const Value.absent()
          : Value(publicContactPhone),
    );
  }

  factory PublicGuide.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PublicGuide(
      id: serializer.fromJson<String>(json['id']),
      title: serializer.fromJson<String>(json['title']),
      summary: serializer.fromJson<String>(json['summary']),
      body: serializer.fromJson<String>(json['body']),
      sourceLabel: serializer.fromJson<String>(json['sourceLabel']),
      verifiedAtUtc: serializer.fromJson<DateTime>(json['verifiedAtUtc']),
      dataMode: serializer.fromJson<String>(json['dataMode']),
      publicContactPhone: serializer.fromJson<String?>(
        json['publicContactPhone'],
      ),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'title': serializer.toJson<String>(title),
      'summary': serializer.toJson<String>(summary),
      'body': serializer.toJson<String>(body),
      'sourceLabel': serializer.toJson<String>(sourceLabel),
      'verifiedAtUtc': serializer.toJson<DateTime>(verifiedAtUtc),
      'dataMode': serializer.toJson<String>(dataMode),
      'publicContactPhone': serializer.toJson<String?>(publicContactPhone),
    };
  }

  PublicGuide copyWith({
    String? id,
    String? title,
    String? summary,
    String? body,
    String? sourceLabel,
    DateTime? verifiedAtUtc,
    String? dataMode,
    Value<String?> publicContactPhone = const Value.absent(),
  }) => PublicGuide(
    id: id ?? this.id,
    title: title ?? this.title,
    summary: summary ?? this.summary,
    body: body ?? this.body,
    sourceLabel: sourceLabel ?? this.sourceLabel,
    verifiedAtUtc: verifiedAtUtc ?? this.verifiedAtUtc,
    dataMode: dataMode ?? this.dataMode,
    publicContactPhone: publicContactPhone.present
        ? publicContactPhone.value
        : this.publicContactPhone,
  );
  PublicGuide copyWithCompanion(PublicGuidesCompanion data) {
    return PublicGuide(
      id: data.id.present ? data.id.value : this.id,
      title: data.title.present ? data.title.value : this.title,
      summary: data.summary.present ? data.summary.value : this.summary,
      body: data.body.present ? data.body.value : this.body,
      sourceLabel: data.sourceLabel.present
          ? data.sourceLabel.value
          : this.sourceLabel,
      verifiedAtUtc: data.verifiedAtUtc.present
          ? data.verifiedAtUtc.value
          : this.verifiedAtUtc,
      dataMode: data.dataMode.present ? data.dataMode.value : this.dataMode,
      publicContactPhone: data.publicContactPhone.present
          ? data.publicContactPhone.value
          : this.publicContactPhone,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PublicGuide(')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('summary: $summary, ')
          ..write('body: $body, ')
          ..write('sourceLabel: $sourceLabel, ')
          ..write('verifiedAtUtc: $verifiedAtUtc, ')
          ..write('dataMode: $dataMode, ')
          ..write('publicContactPhone: $publicContactPhone')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    title,
    summary,
    body,
    sourceLabel,
    verifiedAtUtc,
    dataMode,
    publicContactPhone,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PublicGuide &&
          other.id == this.id &&
          other.title == this.title &&
          other.summary == this.summary &&
          other.body == this.body &&
          other.sourceLabel == this.sourceLabel &&
          other.verifiedAtUtc == this.verifiedAtUtc &&
          other.dataMode == this.dataMode &&
          other.publicContactPhone == this.publicContactPhone);
}

class PublicGuidesCompanion extends UpdateCompanion<PublicGuide> {
  final Value<String> id;
  final Value<String> title;
  final Value<String> summary;
  final Value<String> body;
  final Value<String> sourceLabel;
  final Value<DateTime> verifiedAtUtc;
  final Value<String> dataMode;
  final Value<String?> publicContactPhone;
  final Value<int> rowid;
  const PublicGuidesCompanion({
    this.id = const Value.absent(),
    this.title = const Value.absent(),
    this.summary = const Value.absent(),
    this.body = const Value.absent(),
    this.sourceLabel = const Value.absent(),
    this.verifiedAtUtc = const Value.absent(),
    this.dataMode = const Value.absent(),
    this.publicContactPhone = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PublicGuidesCompanion.insert({
    required String id,
    required String title,
    required String summary,
    required String body,
    required String sourceLabel,
    required DateTime verifiedAtUtc,
    required String dataMode,
    this.publicContactPhone = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       title = Value(title),
       summary = Value(summary),
       body = Value(body),
       sourceLabel = Value(sourceLabel),
       verifiedAtUtc = Value(verifiedAtUtc),
       dataMode = Value(dataMode);
  static Insertable<PublicGuide> custom({
    Expression<String>? id,
    Expression<String>? title,
    Expression<String>? summary,
    Expression<String>? body,
    Expression<String>? sourceLabel,
    Expression<DateTime>? verifiedAtUtc,
    Expression<String>? dataMode,
    Expression<String>? publicContactPhone,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (title != null) 'title': title,
      if (summary != null) 'summary': summary,
      if (body != null) 'body': body,
      if (sourceLabel != null) 'source_label': sourceLabel,
      if (verifiedAtUtc != null) 'verified_at_utc': verifiedAtUtc,
      if (dataMode != null) 'data_mode': dataMode,
      if (publicContactPhone != null)
        'public_contact_phone': publicContactPhone,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PublicGuidesCompanion copyWith({
    Value<String>? id,
    Value<String>? title,
    Value<String>? summary,
    Value<String>? body,
    Value<String>? sourceLabel,
    Value<DateTime>? verifiedAtUtc,
    Value<String>? dataMode,
    Value<String?>? publicContactPhone,
    Value<int>? rowid,
  }) {
    return PublicGuidesCompanion(
      id: id ?? this.id,
      title: title ?? this.title,
      summary: summary ?? this.summary,
      body: body ?? this.body,
      sourceLabel: sourceLabel ?? this.sourceLabel,
      verifiedAtUtc: verifiedAtUtc ?? this.verifiedAtUtc,
      dataMode: dataMode ?? this.dataMode,
      publicContactPhone: publicContactPhone ?? this.publicContactPhone,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (summary.present) {
      map['summary'] = Variable<String>(summary.value);
    }
    if (body.present) {
      map['body'] = Variable<String>(body.value);
    }
    if (sourceLabel.present) {
      map['source_label'] = Variable<String>(sourceLabel.value);
    }
    if (verifiedAtUtc.present) {
      map['verified_at_utc'] = Variable<DateTime>(verifiedAtUtc.value);
    }
    if (dataMode.present) {
      map['data_mode'] = Variable<String>(dataMode.value);
    }
    if (publicContactPhone.present) {
      map['public_contact_phone'] = Variable<String>(publicContactPhone.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PublicGuidesCompanion(')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('summary: $summary, ')
          ..write('body: $body, ')
          ..write('sourceLabel: $sourceLabel, ')
          ..write('verifiedAtUtc: $verifiedAtUtc, ')
          ..write('dataMode: $dataMode, ')
          ..write('publicContactPhone: $publicContactPhone, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $PublicSitesTable extends PublicSites
    with TableInfo<$PublicSitesTable, PublicSite> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PublicSitesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  @override
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
    'kind',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _statusMeta = const VerificationMeta('status');
  @override
  late final GeneratedColumn<String> status = GeneratedColumn<String>(
    'status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sourceLabelMeta = const VerificationMeta(
    'sourceLabel',
  );
  @override
  late final GeneratedColumn<String> sourceLabel = GeneratedColumn<String>(
    'source_label',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _dataModeMeta = const VerificationMeta(
    'dataMode',
  );
  @override
  late final GeneratedColumn<String> dataMode = GeneratedColumn<String>(
    'data_mode',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _latitudeMeta = const VerificationMeta(
    'latitude',
  );
  @override
  late final GeneratedColumn<double> latitude = GeneratedColumn<double>(
    'latitude',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _longitudeMeta = const VerificationMeta(
    'longitude',
  );
  @override
  late final GeneratedColumn<double> longitude = GeneratedColumn<double>(
    'longitude',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _coordsVerifiedMeta = const VerificationMeta(
    'coordsVerified',
  );
  @override
  late final GeneratedColumn<bool> coordsVerified = GeneratedColumn<bool>(
    'coords_verified',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("coords_verified" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _capacityMeta = const VerificationMeta(
    'capacity',
  );
  @override
  late final GeneratedColumn<int> capacity = GeneratedColumn<int>(
    'capacity',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _observedOccupancyMeta = const VerificationMeta(
    'observedOccupancy',
  );
  @override
  late final GeneratedColumn<int> observedOccupancy = GeneratedColumn<int>(
    'observed_occupancy',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _reviewedAtUtcMeta = const VerificationMeta(
    'reviewedAtUtc',
  );
  @override
  late final GeneratedColumn<DateTime> reviewedAtUtc =
      GeneratedColumn<DateTime>(
        'reviewed_at_utc',
        aliasedName,
        true,
        type: DriftSqlType.dateTime,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _publicContactPhoneMeta =
      const VerificationMeta('publicContactPhone');
  @override
  late final GeneratedColumn<String> publicContactPhone =
      GeneratedColumn<String>(
        'public_contact_phone',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    name,
    kind,
    status,
    sourceLabel,
    dataMode,
    latitude,
    longitude,
    coordsVerified,
    capacity,
    observedOccupancy,
    reviewedAtUtc,
    publicContactPhone,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'public_sites';
  @override
  VerificationContext validateIntegrity(
    Insertable<PublicSite> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('kind')) {
      context.handle(
        _kindMeta,
        kind.isAcceptableOrUnknown(data['kind']!, _kindMeta),
      );
    } else if (isInserting) {
      context.missing(_kindMeta);
    }
    if (data.containsKey('status')) {
      context.handle(
        _statusMeta,
        status.isAcceptableOrUnknown(data['status']!, _statusMeta),
      );
    } else if (isInserting) {
      context.missing(_statusMeta);
    }
    if (data.containsKey('source_label')) {
      context.handle(
        _sourceLabelMeta,
        sourceLabel.isAcceptableOrUnknown(
          data['source_label']!,
          _sourceLabelMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_sourceLabelMeta);
    }
    if (data.containsKey('data_mode')) {
      context.handle(
        _dataModeMeta,
        dataMode.isAcceptableOrUnknown(data['data_mode']!, _dataModeMeta),
      );
    } else if (isInserting) {
      context.missing(_dataModeMeta);
    }
    if (data.containsKey('latitude')) {
      context.handle(
        _latitudeMeta,
        latitude.isAcceptableOrUnknown(data['latitude']!, _latitudeMeta),
      );
    }
    if (data.containsKey('longitude')) {
      context.handle(
        _longitudeMeta,
        longitude.isAcceptableOrUnknown(data['longitude']!, _longitudeMeta),
      );
    }
    if (data.containsKey('coords_verified')) {
      context.handle(
        _coordsVerifiedMeta,
        coordsVerified.isAcceptableOrUnknown(
          data['coords_verified']!,
          _coordsVerifiedMeta,
        ),
      );
    }
    if (data.containsKey('capacity')) {
      context.handle(
        _capacityMeta,
        capacity.isAcceptableOrUnknown(data['capacity']!, _capacityMeta),
      );
    }
    if (data.containsKey('observed_occupancy')) {
      context.handle(
        _observedOccupancyMeta,
        observedOccupancy.isAcceptableOrUnknown(
          data['observed_occupancy']!,
          _observedOccupancyMeta,
        ),
      );
    }
    if (data.containsKey('reviewed_at_utc')) {
      context.handle(
        _reviewedAtUtcMeta,
        reviewedAtUtc.isAcceptableOrUnknown(
          data['reviewed_at_utc']!,
          _reviewedAtUtcMeta,
        ),
      );
    }
    if (data.containsKey('public_contact_phone')) {
      context.handle(
        _publicContactPhoneMeta,
        publicContactPhone.isAcceptableOrUnknown(
          data['public_contact_phone']!,
          _publicContactPhoneMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  PublicSite map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PublicSite(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      kind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kind'],
      )!,
      status: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}status'],
      )!,
      sourceLabel: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source_label'],
      )!,
      dataMode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}data_mode'],
      )!,
      latitude: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}latitude'],
      ),
      longitude: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}longitude'],
      ),
      coordsVerified: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}coords_verified'],
      )!,
      capacity: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}capacity'],
      ),
      observedOccupancy: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}observed_occupancy'],
      ),
      reviewedAtUtc: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}reviewed_at_utc'],
      ),
      publicContactPhone: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}public_contact_phone'],
      ),
    );
  }

  @override
  $PublicSitesTable createAlias(String alias) {
    return $PublicSitesTable(attachedDatabase, alias);
  }
}

class PublicSite extends DataClass implements Insertable<PublicSite> {
  final String id;
  final String name;
  final String kind;
  final String status;
  final String sourceLabel;
  final String dataMode;
  final double? latitude;
  final double? longitude;
  final bool coordsVerified;
  final int? capacity;
  final int? observedOccupancy;
  final DateTime? reviewedAtUtc;
  final String? publicContactPhone;
  const PublicSite({
    required this.id,
    required this.name,
    required this.kind,
    required this.status,
    required this.sourceLabel,
    required this.dataMode,
    this.latitude,
    this.longitude,
    required this.coordsVerified,
    this.capacity,
    this.observedOccupancy,
    this.reviewedAtUtc,
    this.publicContactPhone,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['name'] = Variable<String>(name);
    map['kind'] = Variable<String>(kind);
    map['status'] = Variable<String>(status);
    map['source_label'] = Variable<String>(sourceLabel);
    map['data_mode'] = Variable<String>(dataMode);
    if (!nullToAbsent || latitude != null) {
      map['latitude'] = Variable<double>(latitude);
    }
    if (!nullToAbsent || longitude != null) {
      map['longitude'] = Variable<double>(longitude);
    }
    map['coords_verified'] = Variable<bool>(coordsVerified);
    if (!nullToAbsent || capacity != null) {
      map['capacity'] = Variable<int>(capacity);
    }
    if (!nullToAbsent || observedOccupancy != null) {
      map['observed_occupancy'] = Variable<int>(observedOccupancy);
    }
    if (!nullToAbsent || reviewedAtUtc != null) {
      map['reviewed_at_utc'] = Variable<DateTime>(reviewedAtUtc);
    }
    if (!nullToAbsent || publicContactPhone != null) {
      map['public_contact_phone'] = Variable<String>(publicContactPhone);
    }
    return map;
  }

  PublicSitesCompanion toCompanion(bool nullToAbsent) {
    return PublicSitesCompanion(
      id: Value(id),
      name: Value(name),
      kind: Value(kind),
      status: Value(status),
      sourceLabel: Value(sourceLabel),
      dataMode: Value(dataMode),
      latitude: latitude == null && nullToAbsent
          ? const Value.absent()
          : Value(latitude),
      longitude: longitude == null && nullToAbsent
          ? const Value.absent()
          : Value(longitude),
      coordsVerified: Value(coordsVerified),
      capacity: capacity == null && nullToAbsent
          ? const Value.absent()
          : Value(capacity),
      observedOccupancy: observedOccupancy == null && nullToAbsent
          ? const Value.absent()
          : Value(observedOccupancy),
      reviewedAtUtc: reviewedAtUtc == null && nullToAbsent
          ? const Value.absent()
          : Value(reviewedAtUtc),
      publicContactPhone: publicContactPhone == null && nullToAbsent
          ? const Value.absent()
          : Value(publicContactPhone),
    );
  }

  factory PublicSite.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PublicSite(
      id: serializer.fromJson<String>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      kind: serializer.fromJson<String>(json['kind']),
      status: serializer.fromJson<String>(json['status']),
      sourceLabel: serializer.fromJson<String>(json['sourceLabel']),
      dataMode: serializer.fromJson<String>(json['dataMode']),
      latitude: serializer.fromJson<double?>(json['latitude']),
      longitude: serializer.fromJson<double?>(json['longitude']),
      coordsVerified: serializer.fromJson<bool>(json['coordsVerified']),
      capacity: serializer.fromJson<int?>(json['capacity']),
      observedOccupancy: serializer.fromJson<int?>(json['observedOccupancy']),
      reviewedAtUtc: serializer.fromJson<DateTime?>(json['reviewedAtUtc']),
      publicContactPhone: serializer.fromJson<String?>(
        json['publicContactPhone'],
      ),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'name': serializer.toJson<String>(name),
      'kind': serializer.toJson<String>(kind),
      'status': serializer.toJson<String>(status),
      'sourceLabel': serializer.toJson<String>(sourceLabel),
      'dataMode': serializer.toJson<String>(dataMode),
      'latitude': serializer.toJson<double?>(latitude),
      'longitude': serializer.toJson<double?>(longitude),
      'coordsVerified': serializer.toJson<bool>(coordsVerified),
      'capacity': serializer.toJson<int?>(capacity),
      'observedOccupancy': serializer.toJson<int?>(observedOccupancy),
      'reviewedAtUtc': serializer.toJson<DateTime?>(reviewedAtUtc),
      'publicContactPhone': serializer.toJson<String?>(publicContactPhone),
    };
  }

  PublicSite copyWith({
    String? id,
    String? name,
    String? kind,
    String? status,
    String? sourceLabel,
    String? dataMode,
    Value<double?> latitude = const Value.absent(),
    Value<double?> longitude = const Value.absent(),
    bool? coordsVerified,
    Value<int?> capacity = const Value.absent(),
    Value<int?> observedOccupancy = const Value.absent(),
    Value<DateTime?> reviewedAtUtc = const Value.absent(),
    Value<String?> publicContactPhone = const Value.absent(),
  }) => PublicSite(
    id: id ?? this.id,
    name: name ?? this.name,
    kind: kind ?? this.kind,
    status: status ?? this.status,
    sourceLabel: sourceLabel ?? this.sourceLabel,
    dataMode: dataMode ?? this.dataMode,
    latitude: latitude.present ? latitude.value : this.latitude,
    longitude: longitude.present ? longitude.value : this.longitude,
    coordsVerified: coordsVerified ?? this.coordsVerified,
    capacity: capacity.present ? capacity.value : this.capacity,
    observedOccupancy: observedOccupancy.present
        ? observedOccupancy.value
        : this.observedOccupancy,
    reviewedAtUtc: reviewedAtUtc.present
        ? reviewedAtUtc.value
        : this.reviewedAtUtc,
    publicContactPhone: publicContactPhone.present
        ? publicContactPhone.value
        : this.publicContactPhone,
  );
  PublicSite copyWithCompanion(PublicSitesCompanion data) {
    return PublicSite(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      kind: data.kind.present ? data.kind.value : this.kind,
      status: data.status.present ? data.status.value : this.status,
      sourceLabel: data.sourceLabel.present
          ? data.sourceLabel.value
          : this.sourceLabel,
      dataMode: data.dataMode.present ? data.dataMode.value : this.dataMode,
      latitude: data.latitude.present ? data.latitude.value : this.latitude,
      longitude: data.longitude.present ? data.longitude.value : this.longitude,
      coordsVerified: data.coordsVerified.present
          ? data.coordsVerified.value
          : this.coordsVerified,
      capacity: data.capacity.present ? data.capacity.value : this.capacity,
      observedOccupancy: data.observedOccupancy.present
          ? data.observedOccupancy.value
          : this.observedOccupancy,
      reviewedAtUtc: data.reviewedAtUtc.present
          ? data.reviewedAtUtc.value
          : this.reviewedAtUtc,
      publicContactPhone: data.publicContactPhone.present
          ? data.publicContactPhone.value
          : this.publicContactPhone,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PublicSite(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('kind: $kind, ')
          ..write('status: $status, ')
          ..write('sourceLabel: $sourceLabel, ')
          ..write('dataMode: $dataMode, ')
          ..write('latitude: $latitude, ')
          ..write('longitude: $longitude, ')
          ..write('coordsVerified: $coordsVerified, ')
          ..write('capacity: $capacity, ')
          ..write('observedOccupancy: $observedOccupancy, ')
          ..write('reviewedAtUtc: $reviewedAtUtc, ')
          ..write('publicContactPhone: $publicContactPhone')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    name,
    kind,
    status,
    sourceLabel,
    dataMode,
    latitude,
    longitude,
    coordsVerified,
    capacity,
    observedOccupancy,
    reviewedAtUtc,
    publicContactPhone,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PublicSite &&
          other.id == this.id &&
          other.name == this.name &&
          other.kind == this.kind &&
          other.status == this.status &&
          other.sourceLabel == this.sourceLabel &&
          other.dataMode == this.dataMode &&
          other.latitude == this.latitude &&
          other.longitude == this.longitude &&
          other.coordsVerified == this.coordsVerified &&
          other.capacity == this.capacity &&
          other.observedOccupancy == this.observedOccupancy &&
          other.reviewedAtUtc == this.reviewedAtUtc &&
          other.publicContactPhone == this.publicContactPhone);
}

class PublicSitesCompanion extends UpdateCompanion<PublicSite> {
  final Value<String> id;
  final Value<String> name;
  final Value<String> kind;
  final Value<String> status;
  final Value<String> sourceLabel;
  final Value<String> dataMode;
  final Value<double?> latitude;
  final Value<double?> longitude;
  final Value<bool> coordsVerified;
  final Value<int?> capacity;
  final Value<int?> observedOccupancy;
  final Value<DateTime?> reviewedAtUtc;
  final Value<String?> publicContactPhone;
  final Value<int> rowid;
  const PublicSitesCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.kind = const Value.absent(),
    this.status = const Value.absent(),
    this.sourceLabel = const Value.absent(),
    this.dataMode = const Value.absent(),
    this.latitude = const Value.absent(),
    this.longitude = const Value.absent(),
    this.coordsVerified = const Value.absent(),
    this.capacity = const Value.absent(),
    this.observedOccupancy = const Value.absent(),
    this.reviewedAtUtc = const Value.absent(),
    this.publicContactPhone = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PublicSitesCompanion.insert({
    required String id,
    required String name,
    required String kind,
    required String status,
    required String sourceLabel,
    required String dataMode,
    this.latitude = const Value.absent(),
    this.longitude = const Value.absent(),
    this.coordsVerified = const Value.absent(),
    this.capacity = const Value.absent(),
    this.observedOccupancy = const Value.absent(),
    this.reviewedAtUtc = const Value.absent(),
    this.publicContactPhone = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       name = Value(name),
       kind = Value(kind),
       status = Value(status),
       sourceLabel = Value(sourceLabel),
       dataMode = Value(dataMode);
  static Insertable<PublicSite> custom({
    Expression<String>? id,
    Expression<String>? name,
    Expression<String>? kind,
    Expression<String>? status,
    Expression<String>? sourceLabel,
    Expression<String>? dataMode,
    Expression<double>? latitude,
    Expression<double>? longitude,
    Expression<bool>? coordsVerified,
    Expression<int>? capacity,
    Expression<int>? observedOccupancy,
    Expression<DateTime>? reviewedAtUtc,
    Expression<String>? publicContactPhone,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (kind != null) 'kind': kind,
      if (status != null) 'status': status,
      if (sourceLabel != null) 'source_label': sourceLabel,
      if (dataMode != null) 'data_mode': dataMode,
      if (latitude != null) 'latitude': latitude,
      if (longitude != null) 'longitude': longitude,
      if (coordsVerified != null) 'coords_verified': coordsVerified,
      if (capacity != null) 'capacity': capacity,
      if (observedOccupancy != null) 'observed_occupancy': observedOccupancy,
      if (reviewedAtUtc != null) 'reviewed_at_utc': reviewedAtUtc,
      if (publicContactPhone != null)
        'public_contact_phone': publicContactPhone,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PublicSitesCompanion copyWith({
    Value<String>? id,
    Value<String>? name,
    Value<String>? kind,
    Value<String>? status,
    Value<String>? sourceLabel,
    Value<String>? dataMode,
    Value<double?>? latitude,
    Value<double?>? longitude,
    Value<bool>? coordsVerified,
    Value<int?>? capacity,
    Value<int?>? observedOccupancy,
    Value<DateTime?>? reviewedAtUtc,
    Value<String?>? publicContactPhone,
    Value<int>? rowid,
  }) {
    return PublicSitesCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      kind: kind ?? this.kind,
      status: status ?? this.status,
      sourceLabel: sourceLabel ?? this.sourceLabel,
      dataMode: dataMode ?? this.dataMode,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      coordsVerified: coordsVerified ?? this.coordsVerified,
      capacity: capacity ?? this.capacity,
      observedOccupancy: observedOccupancy ?? this.observedOccupancy,
      reviewedAtUtc: reviewedAtUtc ?? this.reviewedAtUtc,
      publicContactPhone: publicContactPhone ?? this.publicContactPhone,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (sourceLabel.present) {
      map['source_label'] = Variable<String>(sourceLabel.value);
    }
    if (dataMode.present) {
      map['data_mode'] = Variable<String>(dataMode.value);
    }
    if (latitude.present) {
      map['latitude'] = Variable<double>(latitude.value);
    }
    if (longitude.present) {
      map['longitude'] = Variable<double>(longitude.value);
    }
    if (coordsVerified.present) {
      map['coords_verified'] = Variable<bool>(coordsVerified.value);
    }
    if (capacity.present) {
      map['capacity'] = Variable<int>(capacity.value);
    }
    if (observedOccupancy.present) {
      map['observed_occupancy'] = Variable<int>(observedOccupancy.value);
    }
    if (reviewedAtUtc.present) {
      map['reviewed_at_utc'] = Variable<DateTime>(reviewedAtUtc.value);
    }
    if (publicContactPhone.present) {
      map['public_contact_phone'] = Variable<String>(publicContactPhone.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PublicSitesCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('kind: $kind, ')
          ..write('status: $status, ')
          ..write('sourceLabel: $sourceLabel, ')
          ..write('dataMode: $dataMode, ')
          ..write('latitude: $latitude, ')
          ..write('longitude: $longitude, ')
          ..write('coordsVerified: $coordsVerified, ')
          ..write('capacity: $capacity, ')
          ..write('observedOccupancy: $observedOccupancy, ')
          ..write('reviewedAtUtc: $reviewedAtUtc, ')
          ..write('publicContactPhone: $publicContactPhone, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SessionMetasTable extends SessionMetas
    with TableInfo<$SessionMetasTable, SessionMeta> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SessionMetasTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _accountIdMeta = const VerificationMeta(
    'accountId',
  );
  @override
  late final GeneratedColumn<String> accountId = GeneratedColumn<String>(
    'account_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _membershipIdMeta = const VerificationMeta(
    'membershipId',
  );
  @override
  late final GeneratedColumn<String> membershipId = GeneratedColumn<String>(
    'membership_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _communityIdMeta = const VerificationMeta(
    'communityId',
  );
  @override
  late final GeneratedColumn<String> communityId = GeneratedColumn<String>(
    'community_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _communityLabelMeta = const VerificationMeta(
    'communityLabel',
  );
  @override
  late final GeneratedColumn<String> communityLabel = GeneratedColumn<String>(
    'community_label',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _areaIdMeta = const VerificationMeta('areaId');
  @override
  late final GeneratedColumn<String> areaId = GeneratedColumn<String>(
    'area_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _roleMeta = const VerificationMeta('role');
  @override
  late final GeneratedColumn<String> role = GeneratedColumn<String>(
    'role',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _appModeMeta = const VerificationMeta(
    'appMode',
  );
  @override
  late final GeneratedColumn<String> appMode = GeneratedColumn<String>(
    'app_mode',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('operational'),
  );
  static const VerificationMeta _dataModeMeta = const VerificationMeta(
    'dataMode',
  );
  @override
  late final GeneratedColumn<String> dataMode = GeneratedColumn<String>(
    'data_mode',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('fixture'),
  );
  static const VerificationMeta _deviceIdMeta = const VerificationMeta(
    'deviceId',
  );
  @override
  late final GeneratedColumn<String> deviceId = GeneratedColumn<String>(
    'device_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _keyIdMeta = const VerificationMeta('keyId');
  @override
  late final GeneratedColumn<String> keyId = GeneratedColumn<String>(
    'key_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _leaseIdMeta = const VerificationMeta(
    'leaseId',
  );
  @override
  late final GeneratedColumn<String> leaseId = GeneratedColumn<String>(
    'lease_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _scopeEpochMeta = const VerificationMeta(
    'scopeEpoch',
  );
  @override
  late final GeneratedColumn<int> scopeEpoch = GeneratedColumn<int>(
    'scope_epoch',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _mustChangePasswordMeta =
      const VerificationMeta('mustChangePassword');
  @override
  late final GeneratedColumn<bool> mustChangePassword = GeneratedColumn<bool>(
    'must_change_password',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("must_change_password" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _leaseStatusMeta = const VerificationMeta(
    'leaseStatus',
  );
  @override
  late final GeneratedColumn<String> leaseStatus = GeneratedColumn<String>(
    'lease_status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('none'),
  );
  static const VerificationMeta _leaseIssuedAtUtcMeta = const VerificationMeta(
    'leaseIssuedAtUtc',
  );
  @override
  late final GeneratedColumn<DateTime> leaseIssuedAtUtc =
      GeneratedColumn<DateTime>(
        'lease_issued_at_utc',
        aliasedName,
        true,
        type: DriftSqlType.dateTime,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _leaseExpiresAtUtcMeta = const VerificationMeta(
    'leaseExpiresAtUtc',
  );
  @override
  late final GeneratedColumn<DateTime> leaseExpiresAtUtc =
      GeneratedColumn<DateTime>(
        'lease_expires_at_utc',
        aliasedName,
        true,
        type: DriftSqlType.dateTime,
        requiredDuringInsert: false,
      );
  @override
  List<GeneratedColumn> get $columns => [
    accountId,
    membershipId,
    communityId,
    communityLabel,
    areaId,
    role,
    appMode,
    dataMode,
    deviceId,
    keyId,
    leaseId,
    scopeEpoch,
    mustChangePassword,
    leaseStatus,
    leaseIssuedAtUtc,
    leaseExpiresAtUtc,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'session_metas';
  @override
  VerificationContext validateIntegrity(
    Insertable<SessionMeta> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('account_id')) {
      context.handle(
        _accountIdMeta,
        accountId.isAcceptableOrUnknown(data['account_id']!, _accountIdMeta),
      );
    } else if (isInserting) {
      context.missing(_accountIdMeta);
    }
    if (data.containsKey('membership_id')) {
      context.handle(
        _membershipIdMeta,
        membershipId.isAcceptableOrUnknown(
          data['membership_id']!,
          _membershipIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_membershipIdMeta);
    }
    if (data.containsKey('community_id')) {
      context.handle(
        _communityIdMeta,
        communityId.isAcceptableOrUnknown(
          data['community_id']!,
          _communityIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_communityIdMeta);
    }
    if (data.containsKey('community_label')) {
      context.handle(
        _communityLabelMeta,
        communityLabel.isAcceptableOrUnknown(
          data['community_label']!,
          _communityLabelMeta,
        ),
      );
    }
    if (data.containsKey('area_id')) {
      context.handle(
        _areaIdMeta,
        areaId.isAcceptableOrUnknown(data['area_id']!, _areaIdMeta),
      );
    }
    if (data.containsKey('role')) {
      context.handle(
        _roleMeta,
        role.isAcceptableOrUnknown(data['role']!, _roleMeta),
      );
    } else if (isInserting) {
      context.missing(_roleMeta);
    }
    if (data.containsKey('app_mode')) {
      context.handle(
        _appModeMeta,
        appMode.isAcceptableOrUnknown(data['app_mode']!, _appModeMeta),
      );
    }
    if (data.containsKey('data_mode')) {
      context.handle(
        _dataModeMeta,
        dataMode.isAcceptableOrUnknown(data['data_mode']!, _dataModeMeta),
      );
    }
    if (data.containsKey('device_id')) {
      context.handle(
        _deviceIdMeta,
        deviceId.isAcceptableOrUnknown(data['device_id']!, _deviceIdMeta),
      );
    }
    if (data.containsKey('key_id')) {
      context.handle(
        _keyIdMeta,
        keyId.isAcceptableOrUnknown(data['key_id']!, _keyIdMeta),
      );
    }
    if (data.containsKey('lease_id')) {
      context.handle(
        _leaseIdMeta,
        leaseId.isAcceptableOrUnknown(data['lease_id']!, _leaseIdMeta),
      );
    }
    if (data.containsKey('scope_epoch')) {
      context.handle(
        _scopeEpochMeta,
        scopeEpoch.isAcceptableOrUnknown(data['scope_epoch']!, _scopeEpochMeta),
      );
    }
    if (data.containsKey('must_change_password')) {
      context.handle(
        _mustChangePasswordMeta,
        mustChangePassword.isAcceptableOrUnknown(
          data['must_change_password']!,
          _mustChangePasswordMeta,
        ),
      );
    }
    if (data.containsKey('lease_status')) {
      context.handle(
        _leaseStatusMeta,
        leaseStatus.isAcceptableOrUnknown(
          data['lease_status']!,
          _leaseStatusMeta,
        ),
      );
    }
    if (data.containsKey('lease_issued_at_utc')) {
      context.handle(
        _leaseIssuedAtUtcMeta,
        leaseIssuedAtUtc.isAcceptableOrUnknown(
          data['lease_issued_at_utc']!,
          _leaseIssuedAtUtcMeta,
        ),
      );
    }
    if (data.containsKey('lease_expires_at_utc')) {
      context.handle(
        _leaseExpiresAtUtcMeta,
        leaseExpiresAtUtc.isAcceptableOrUnknown(
          data['lease_expires_at_utc']!,
          _leaseExpiresAtUtcMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {accountId};
  @override
  SessionMeta map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SessionMeta(
      accountId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}account_id'],
      )!,
      membershipId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}membership_id'],
      )!,
      communityId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}community_id'],
      )!,
      communityLabel: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}community_label'],
      ),
      areaId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}area_id'],
      ),
      role: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}role'],
      )!,
      appMode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}app_mode'],
      )!,
      dataMode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}data_mode'],
      )!,
      deviceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}device_id'],
      ),
      keyId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}key_id'],
      ),
      leaseId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}lease_id'],
      ),
      scopeEpoch: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}scope_epoch'],
      )!,
      mustChangePassword: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}must_change_password'],
      )!,
      leaseStatus: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}lease_status'],
      )!,
      leaseIssuedAtUtc: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}lease_issued_at_utc'],
      ),
      leaseExpiresAtUtc: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}lease_expires_at_utc'],
      ),
    );
  }

  @override
  $SessionMetasTable createAlias(String alias) {
    return $SessionMetasTable(attachedDatabase, alias);
  }
}

class SessionMeta extends DataClass implements Insertable<SessionMeta> {
  final String accountId;
  final String membershipId;
  final String communityId;
  final String? communityLabel;
  final String? areaId;
  final String role;
  final String appMode;
  final String dataMode;
  final String? deviceId;
  final String? keyId;
  final String? leaseId;
  final int scopeEpoch;
  final bool mustChangePassword;
  final String leaseStatus;
  final DateTime? leaseIssuedAtUtc;
  final DateTime? leaseExpiresAtUtc;
  const SessionMeta({
    required this.accountId,
    required this.membershipId,
    required this.communityId,
    this.communityLabel,
    this.areaId,
    required this.role,
    required this.appMode,
    required this.dataMode,
    this.deviceId,
    this.keyId,
    this.leaseId,
    required this.scopeEpoch,
    required this.mustChangePassword,
    required this.leaseStatus,
    this.leaseIssuedAtUtc,
    this.leaseExpiresAtUtc,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['account_id'] = Variable<String>(accountId);
    map['membership_id'] = Variable<String>(membershipId);
    map['community_id'] = Variable<String>(communityId);
    if (!nullToAbsent || communityLabel != null) {
      map['community_label'] = Variable<String>(communityLabel);
    }
    if (!nullToAbsent || areaId != null) {
      map['area_id'] = Variable<String>(areaId);
    }
    map['role'] = Variable<String>(role);
    map['app_mode'] = Variable<String>(appMode);
    map['data_mode'] = Variable<String>(dataMode);
    if (!nullToAbsent || deviceId != null) {
      map['device_id'] = Variable<String>(deviceId);
    }
    if (!nullToAbsent || keyId != null) {
      map['key_id'] = Variable<String>(keyId);
    }
    if (!nullToAbsent || leaseId != null) {
      map['lease_id'] = Variable<String>(leaseId);
    }
    map['scope_epoch'] = Variable<int>(scopeEpoch);
    map['must_change_password'] = Variable<bool>(mustChangePassword);
    map['lease_status'] = Variable<String>(leaseStatus);
    if (!nullToAbsent || leaseIssuedAtUtc != null) {
      map['lease_issued_at_utc'] = Variable<DateTime>(leaseIssuedAtUtc);
    }
    if (!nullToAbsent || leaseExpiresAtUtc != null) {
      map['lease_expires_at_utc'] = Variable<DateTime>(leaseExpiresAtUtc);
    }
    return map;
  }

  SessionMetasCompanion toCompanion(bool nullToAbsent) {
    return SessionMetasCompanion(
      accountId: Value(accountId),
      membershipId: Value(membershipId),
      communityId: Value(communityId),
      communityLabel: communityLabel == null && nullToAbsent
          ? const Value.absent()
          : Value(communityLabel),
      areaId: areaId == null && nullToAbsent
          ? const Value.absent()
          : Value(areaId),
      role: Value(role),
      appMode: Value(appMode),
      dataMode: Value(dataMode),
      deviceId: deviceId == null && nullToAbsent
          ? const Value.absent()
          : Value(deviceId),
      keyId: keyId == null && nullToAbsent
          ? const Value.absent()
          : Value(keyId),
      leaseId: leaseId == null && nullToAbsent
          ? const Value.absent()
          : Value(leaseId),
      scopeEpoch: Value(scopeEpoch),
      mustChangePassword: Value(mustChangePassword),
      leaseStatus: Value(leaseStatus),
      leaseIssuedAtUtc: leaseIssuedAtUtc == null && nullToAbsent
          ? const Value.absent()
          : Value(leaseIssuedAtUtc),
      leaseExpiresAtUtc: leaseExpiresAtUtc == null && nullToAbsent
          ? const Value.absent()
          : Value(leaseExpiresAtUtc),
    );
  }

  factory SessionMeta.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SessionMeta(
      accountId: serializer.fromJson<String>(json['accountId']),
      membershipId: serializer.fromJson<String>(json['membershipId']),
      communityId: serializer.fromJson<String>(json['communityId']),
      communityLabel: serializer.fromJson<String?>(json['communityLabel']),
      areaId: serializer.fromJson<String?>(json['areaId']),
      role: serializer.fromJson<String>(json['role']),
      appMode: serializer.fromJson<String>(json['appMode']),
      dataMode: serializer.fromJson<String>(json['dataMode']),
      deviceId: serializer.fromJson<String?>(json['deviceId']),
      keyId: serializer.fromJson<String?>(json['keyId']),
      leaseId: serializer.fromJson<String?>(json['leaseId']),
      scopeEpoch: serializer.fromJson<int>(json['scopeEpoch']),
      mustChangePassword: serializer.fromJson<bool>(json['mustChangePassword']),
      leaseStatus: serializer.fromJson<String>(json['leaseStatus']),
      leaseIssuedAtUtc: serializer.fromJson<DateTime?>(
        json['leaseIssuedAtUtc'],
      ),
      leaseExpiresAtUtc: serializer.fromJson<DateTime?>(
        json['leaseExpiresAtUtc'],
      ),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'accountId': serializer.toJson<String>(accountId),
      'membershipId': serializer.toJson<String>(membershipId),
      'communityId': serializer.toJson<String>(communityId),
      'communityLabel': serializer.toJson<String?>(communityLabel),
      'areaId': serializer.toJson<String?>(areaId),
      'role': serializer.toJson<String>(role),
      'appMode': serializer.toJson<String>(appMode),
      'dataMode': serializer.toJson<String>(dataMode),
      'deviceId': serializer.toJson<String?>(deviceId),
      'keyId': serializer.toJson<String?>(keyId),
      'leaseId': serializer.toJson<String?>(leaseId),
      'scopeEpoch': serializer.toJson<int>(scopeEpoch),
      'mustChangePassword': serializer.toJson<bool>(mustChangePassword),
      'leaseStatus': serializer.toJson<String>(leaseStatus),
      'leaseIssuedAtUtc': serializer.toJson<DateTime?>(leaseIssuedAtUtc),
      'leaseExpiresAtUtc': serializer.toJson<DateTime?>(leaseExpiresAtUtc),
    };
  }

  SessionMeta copyWith({
    String? accountId,
    String? membershipId,
    String? communityId,
    Value<String?> communityLabel = const Value.absent(),
    Value<String?> areaId = const Value.absent(),
    String? role,
    String? appMode,
    String? dataMode,
    Value<String?> deviceId = const Value.absent(),
    Value<String?> keyId = const Value.absent(),
    Value<String?> leaseId = const Value.absent(),
    int? scopeEpoch,
    bool? mustChangePassword,
    String? leaseStatus,
    Value<DateTime?> leaseIssuedAtUtc = const Value.absent(),
    Value<DateTime?> leaseExpiresAtUtc = const Value.absent(),
  }) => SessionMeta(
    accountId: accountId ?? this.accountId,
    membershipId: membershipId ?? this.membershipId,
    communityId: communityId ?? this.communityId,
    communityLabel: communityLabel.present
        ? communityLabel.value
        : this.communityLabel,
    areaId: areaId.present ? areaId.value : this.areaId,
    role: role ?? this.role,
    appMode: appMode ?? this.appMode,
    dataMode: dataMode ?? this.dataMode,
    deviceId: deviceId.present ? deviceId.value : this.deviceId,
    keyId: keyId.present ? keyId.value : this.keyId,
    leaseId: leaseId.present ? leaseId.value : this.leaseId,
    scopeEpoch: scopeEpoch ?? this.scopeEpoch,
    mustChangePassword: mustChangePassword ?? this.mustChangePassword,
    leaseStatus: leaseStatus ?? this.leaseStatus,
    leaseIssuedAtUtc: leaseIssuedAtUtc.present
        ? leaseIssuedAtUtc.value
        : this.leaseIssuedAtUtc,
    leaseExpiresAtUtc: leaseExpiresAtUtc.present
        ? leaseExpiresAtUtc.value
        : this.leaseExpiresAtUtc,
  );
  SessionMeta copyWithCompanion(SessionMetasCompanion data) {
    return SessionMeta(
      accountId: data.accountId.present ? data.accountId.value : this.accountId,
      membershipId: data.membershipId.present
          ? data.membershipId.value
          : this.membershipId,
      communityId: data.communityId.present
          ? data.communityId.value
          : this.communityId,
      communityLabel: data.communityLabel.present
          ? data.communityLabel.value
          : this.communityLabel,
      areaId: data.areaId.present ? data.areaId.value : this.areaId,
      role: data.role.present ? data.role.value : this.role,
      appMode: data.appMode.present ? data.appMode.value : this.appMode,
      dataMode: data.dataMode.present ? data.dataMode.value : this.dataMode,
      deviceId: data.deviceId.present ? data.deviceId.value : this.deviceId,
      keyId: data.keyId.present ? data.keyId.value : this.keyId,
      leaseId: data.leaseId.present ? data.leaseId.value : this.leaseId,
      scopeEpoch: data.scopeEpoch.present
          ? data.scopeEpoch.value
          : this.scopeEpoch,
      mustChangePassword: data.mustChangePassword.present
          ? data.mustChangePassword.value
          : this.mustChangePassword,
      leaseStatus: data.leaseStatus.present
          ? data.leaseStatus.value
          : this.leaseStatus,
      leaseIssuedAtUtc: data.leaseIssuedAtUtc.present
          ? data.leaseIssuedAtUtc.value
          : this.leaseIssuedAtUtc,
      leaseExpiresAtUtc: data.leaseExpiresAtUtc.present
          ? data.leaseExpiresAtUtc.value
          : this.leaseExpiresAtUtc,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SessionMeta(')
          ..write('accountId: $accountId, ')
          ..write('membershipId: $membershipId, ')
          ..write('communityId: $communityId, ')
          ..write('communityLabel: $communityLabel, ')
          ..write('areaId: $areaId, ')
          ..write('role: $role, ')
          ..write('appMode: $appMode, ')
          ..write('dataMode: $dataMode, ')
          ..write('deviceId: $deviceId, ')
          ..write('keyId: $keyId, ')
          ..write('leaseId: $leaseId, ')
          ..write('scopeEpoch: $scopeEpoch, ')
          ..write('mustChangePassword: $mustChangePassword, ')
          ..write('leaseStatus: $leaseStatus, ')
          ..write('leaseIssuedAtUtc: $leaseIssuedAtUtc, ')
          ..write('leaseExpiresAtUtc: $leaseExpiresAtUtc')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    accountId,
    membershipId,
    communityId,
    communityLabel,
    areaId,
    role,
    appMode,
    dataMode,
    deviceId,
    keyId,
    leaseId,
    scopeEpoch,
    mustChangePassword,
    leaseStatus,
    leaseIssuedAtUtc,
    leaseExpiresAtUtc,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SessionMeta &&
          other.accountId == this.accountId &&
          other.membershipId == this.membershipId &&
          other.communityId == this.communityId &&
          other.communityLabel == this.communityLabel &&
          other.areaId == this.areaId &&
          other.role == this.role &&
          other.appMode == this.appMode &&
          other.dataMode == this.dataMode &&
          other.deviceId == this.deviceId &&
          other.keyId == this.keyId &&
          other.leaseId == this.leaseId &&
          other.scopeEpoch == this.scopeEpoch &&
          other.mustChangePassword == this.mustChangePassword &&
          other.leaseStatus == this.leaseStatus &&
          other.leaseIssuedAtUtc == this.leaseIssuedAtUtc &&
          other.leaseExpiresAtUtc == this.leaseExpiresAtUtc);
}

class SessionMetasCompanion extends UpdateCompanion<SessionMeta> {
  final Value<String> accountId;
  final Value<String> membershipId;
  final Value<String> communityId;
  final Value<String?> communityLabel;
  final Value<String?> areaId;
  final Value<String> role;
  final Value<String> appMode;
  final Value<String> dataMode;
  final Value<String?> deviceId;
  final Value<String?> keyId;
  final Value<String?> leaseId;
  final Value<int> scopeEpoch;
  final Value<bool> mustChangePassword;
  final Value<String> leaseStatus;
  final Value<DateTime?> leaseIssuedAtUtc;
  final Value<DateTime?> leaseExpiresAtUtc;
  final Value<int> rowid;
  const SessionMetasCompanion({
    this.accountId = const Value.absent(),
    this.membershipId = const Value.absent(),
    this.communityId = const Value.absent(),
    this.communityLabel = const Value.absent(),
    this.areaId = const Value.absent(),
    this.role = const Value.absent(),
    this.appMode = const Value.absent(),
    this.dataMode = const Value.absent(),
    this.deviceId = const Value.absent(),
    this.keyId = const Value.absent(),
    this.leaseId = const Value.absent(),
    this.scopeEpoch = const Value.absent(),
    this.mustChangePassword = const Value.absent(),
    this.leaseStatus = const Value.absent(),
    this.leaseIssuedAtUtc = const Value.absent(),
    this.leaseExpiresAtUtc = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SessionMetasCompanion.insert({
    required String accountId,
    required String membershipId,
    required String communityId,
    this.communityLabel = const Value.absent(),
    this.areaId = const Value.absent(),
    required String role,
    this.appMode = const Value.absent(),
    this.dataMode = const Value.absent(),
    this.deviceId = const Value.absent(),
    this.keyId = const Value.absent(),
    this.leaseId = const Value.absent(),
    this.scopeEpoch = const Value.absent(),
    this.mustChangePassword = const Value.absent(),
    this.leaseStatus = const Value.absent(),
    this.leaseIssuedAtUtc = const Value.absent(),
    this.leaseExpiresAtUtc = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : accountId = Value(accountId),
       membershipId = Value(membershipId),
       communityId = Value(communityId),
       role = Value(role);
  static Insertable<SessionMeta> custom({
    Expression<String>? accountId,
    Expression<String>? membershipId,
    Expression<String>? communityId,
    Expression<String>? communityLabel,
    Expression<String>? areaId,
    Expression<String>? role,
    Expression<String>? appMode,
    Expression<String>? dataMode,
    Expression<String>? deviceId,
    Expression<String>? keyId,
    Expression<String>? leaseId,
    Expression<int>? scopeEpoch,
    Expression<bool>? mustChangePassword,
    Expression<String>? leaseStatus,
    Expression<DateTime>? leaseIssuedAtUtc,
    Expression<DateTime>? leaseExpiresAtUtc,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (accountId != null) 'account_id': accountId,
      if (membershipId != null) 'membership_id': membershipId,
      if (communityId != null) 'community_id': communityId,
      if (communityLabel != null) 'community_label': communityLabel,
      if (areaId != null) 'area_id': areaId,
      if (role != null) 'role': role,
      if (appMode != null) 'app_mode': appMode,
      if (dataMode != null) 'data_mode': dataMode,
      if (deviceId != null) 'device_id': deviceId,
      if (keyId != null) 'key_id': keyId,
      if (leaseId != null) 'lease_id': leaseId,
      if (scopeEpoch != null) 'scope_epoch': scopeEpoch,
      if (mustChangePassword != null)
        'must_change_password': mustChangePassword,
      if (leaseStatus != null) 'lease_status': leaseStatus,
      if (leaseIssuedAtUtc != null) 'lease_issued_at_utc': leaseIssuedAtUtc,
      if (leaseExpiresAtUtc != null) 'lease_expires_at_utc': leaseExpiresAtUtc,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SessionMetasCompanion copyWith({
    Value<String>? accountId,
    Value<String>? membershipId,
    Value<String>? communityId,
    Value<String?>? communityLabel,
    Value<String?>? areaId,
    Value<String>? role,
    Value<String>? appMode,
    Value<String>? dataMode,
    Value<String?>? deviceId,
    Value<String?>? keyId,
    Value<String?>? leaseId,
    Value<int>? scopeEpoch,
    Value<bool>? mustChangePassword,
    Value<String>? leaseStatus,
    Value<DateTime?>? leaseIssuedAtUtc,
    Value<DateTime?>? leaseExpiresAtUtc,
    Value<int>? rowid,
  }) {
    return SessionMetasCompanion(
      accountId: accountId ?? this.accountId,
      membershipId: membershipId ?? this.membershipId,
      communityId: communityId ?? this.communityId,
      communityLabel: communityLabel ?? this.communityLabel,
      areaId: areaId ?? this.areaId,
      role: role ?? this.role,
      appMode: appMode ?? this.appMode,
      dataMode: dataMode ?? this.dataMode,
      deviceId: deviceId ?? this.deviceId,
      keyId: keyId ?? this.keyId,
      leaseId: leaseId ?? this.leaseId,
      scopeEpoch: scopeEpoch ?? this.scopeEpoch,
      mustChangePassword: mustChangePassword ?? this.mustChangePassword,
      leaseStatus: leaseStatus ?? this.leaseStatus,
      leaseIssuedAtUtc: leaseIssuedAtUtc ?? this.leaseIssuedAtUtc,
      leaseExpiresAtUtc: leaseExpiresAtUtc ?? this.leaseExpiresAtUtc,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (accountId.present) {
      map['account_id'] = Variable<String>(accountId.value);
    }
    if (membershipId.present) {
      map['membership_id'] = Variable<String>(membershipId.value);
    }
    if (communityId.present) {
      map['community_id'] = Variable<String>(communityId.value);
    }
    if (communityLabel.present) {
      map['community_label'] = Variable<String>(communityLabel.value);
    }
    if (areaId.present) {
      map['area_id'] = Variable<String>(areaId.value);
    }
    if (role.present) {
      map['role'] = Variable<String>(role.value);
    }
    if (appMode.present) {
      map['app_mode'] = Variable<String>(appMode.value);
    }
    if (dataMode.present) {
      map['data_mode'] = Variable<String>(dataMode.value);
    }
    if (deviceId.present) {
      map['device_id'] = Variable<String>(deviceId.value);
    }
    if (keyId.present) {
      map['key_id'] = Variable<String>(keyId.value);
    }
    if (leaseId.present) {
      map['lease_id'] = Variable<String>(leaseId.value);
    }
    if (scopeEpoch.present) {
      map['scope_epoch'] = Variable<int>(scopeEpoch.value);
    }
    if (mustChangePassword.present) {
      map['must_change_password'] = Variable<bool>(mustChangePassword.value);
    }
    if (leaseStatus.present) {
      map['lease_status'] = Variable<String>(leaseStatus.value);
    }
    if (leaseIssuedAtUtc.present) {
      map['lease_issued_at_utc'] = Variable<DateTime>(leaseIssuedAtUtc.value);
    }
    if (leaseExpiresAtUtc.present) {
      map['lease_expires_at_utc'] = Variable<DateTime>(leaseExpiresAtUtc.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SessionMetasCompanion(')
          ..write('accountId: $accountId, ')
          ..write('membershipId: $membershipId, ')
          ..write('communityId: $communityId, ')
          ..write('communityLabel: $communityLabel, ')
          ..write('areaId: $areaId, ')
          ..write('role: $role, ')
          ..write('appMode: $appMode, ')
          ..write('dataMode: $dataMode, ')
          ..write('deviceId: $deviceId, ')
          ..write('keyId: $keyId, ')
          ..write('leaseId: $leaseId, ')
          ..write('scopeEpoch: $scopeEpoch, ')
          ..write('mustChangePassword: $mustChangePassword, ')
          ..write('leaseStatus: $leaseStatus, ')
          ..write('leaseIssuedAtUtc: $leaseIssuedAtUtc, ')
          ..write('leaseExpiresAtUtc: $leaseExpiresAtUtc, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ScopedCyclesTable extends ScopedCycles
    with TableInfo<$ScopedCyclesTable, ScopedCycle> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ScopedCyclesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _accountIdMeta = const VerificationMeta(
    'accountId',
  );
  @override
  late final GeneratedColumn<String> accountId = GeneratedColumn<String>(
    'account_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _communityIdMeta = const VerificationMeta(
    'communityId',
  );
  @override
  late final GeneratedColumn<String> communityId = GeneratedColumn<String>(
    'community_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _modeMeta = const VerificationMeta('mode');
  @override
  late final GeneratedColumn<String> mode = GeneratedColumn<String>(
    'mode',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _reportVersionIdMeta = const VerificationMeta(
    'reportVersionId',
  );
  @override
  late final GeneratedColumn<String> reportVersionId = GeneratedColumn<String>(
    'report_version_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _statusMeta = const VerificationMeta('status');
  @override
  late final GeneratedColumn<String> status = GeneratedColumn<String>(
    'status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _snapshotHouseholdCountMeta =
      const VerificationMeta('snapshotHouseholdCount');
  @override
  late final GeneratedColumn<int> snapshotHouseholdCount = GeneratedColumn<int>(
    'snapshot_household_count',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _confirmedHouseholdCountMeta =
      const VerificationMeta('confirmedHouseholdCount');
  @override
  late final GeneratedColumn<int> confirmedHouseholdCount =
      GeneratedColumn<int>(
        'confirmed_household_count',
        aliasedName,
        false,
        type: DriftSqlType.int,
        requiredDuringInsert: true,
      );
  static const VerificationMeta _versionMeta = const VerificationMeta(
    'version',
  );
  @override
  late final GeneratedColumn<int> version = GeneratedColumn<int>(
    'version',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _openedAtUtcMeta = const VerificationMeta(
    'openedAtUtc',
  );
  @override
  late final GeneratedColumn<DateTime> openedAtUtc = GeneratedColumn<DateTime>(
    'opened_at_utc',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    accountId,
    communityId,
    mode,
    reportVersionId,
    status,
    snapshotHouseholdCount,
    confirmedHouseholdCount,
    version,
    openedAtUtc,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'scoped_cycles';
  @override
  VerificationContext validateIntegrity(
    Insertable<ScopedCycle> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('account_id')) {
      context.handle(
        _accountIdMeta,
        accountId.isAcceptableOrUnknown(data['account_id']!, _accountIdMeta),
      );
    } else if (isInserting) {
      context.missing(_accountIdMeta);
    }
    if (data.containsKey('community_id')) {
      context.handle(
        _communityIdMeta,
        communityId.isAcceptableOrUnknown(
          data['community_id']!,
          _communityIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_communityIdMeta);
    }
    if (data.containsKey('mode')) {
      context.handle(
        _modeMeta,
        mode.isAcceptableOrUnknown(data['mode']!, _modeMeta),
      );
    } else if (isInserting) {
      context.missing(_modeMeta);
    }
    if (data.containsKey('report_version_id')) {
      context.handle(
        _reportVersionIdMeta,
        reportVersionId.isAcceptableOrUnknown(
          data['report_version_id']!,
          _reportVersionIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_reportVersionIdMeta);
    }
    if (data.containsKey('status')) {
      context.handle(
        _statusMeta,
        status.isAcceptableOrUnknown(data['status']!, _statusMeta),
      );
    } else if (isInserting) {
      context.missing(_statusMeta);
    }
    if (data.containsKey('snapshot_household_count')) {
      context.handle(
        _snapshotHouseholdCountMeta,
        snapshotHouseholdCount.isAcceptableOrUnknown(
          data['snapshot_household_count']!,
          _snapshotHouseholdCountMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_snapshotHouseholdCountMeta);
    }
    if (data.containsKey('confirmed_household_count')) {
      context.handle(
        _confirmedHouseholdCountMeta,
        confirmedHouseholdCount.isAcceptableOrUnknown(
          data['confirmed_household_count']!,
          _confirmedHouseholdCountMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_confirmedHouseholdCountMeta);
    }
    if (data.containsKey('version')) {
      context.handle(
        _versionMeta,
        version.isAcceptableOrUnknown(data['version']!, _versionMeta),
      );
    } else if (isInserting) {
      context.missing(_versionMeta);
    }
    if (data.containsKey('opened_at_utc')) {
      context.handle(
        _openedAtUtcMeta,
        openedAtUtc.isAcceptableOrUnknown(
          data['opened_at_utc']!,
          _openedAtUtcMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {accountId, mode, id};
  @override
  ScopedCycle map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ScopedCycle(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      accountId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}account_id'],
      )!,
      communityId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}community_id'],
      )!,
      mode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mode'],
      )!,
      reportVersionId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}report_version_id'],
      )!,
      status: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}status'],
      )!,
      snapshotHouseholdCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}snapshot_household_count'],
      )!,
      confirmedHouseholdCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}confirmed_household_count'],
      )!,
      version: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}version'],
      )!,
      openedAtUtc: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}opened_at_utc'],
      ),
    );
  }

  @override
  $ScopedCyclesTable createAlias(String alias) {
    return $ScopedCyclesTable(attachedDatabase, alias);
  }
}

class ScopedCycle extends DataClass implements Insertable<ScopedCycle> {
  final String id;
  final String accountId;
  final String communityId;
  final String mode;
  final String reportVersionId;
  final String status;
  final int snapshotHouseholdCount;
  final int confirmedHouseholdCount;
  final int version;
  final DateTime? openedAtUtc;
  const ScopedCycle({
    required this.id,
    required this.accountId,
    required this.communityId,
    required this.mode,
    required this.reportVersionId,
    required this.status,
    required this.snapshotHouseholdCount,
    required this.confirmedHouseholdCount,
    required this.version,
    this.openedAtUtc,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['account_id'] = Variable<String>(accountId);
    map['community_id'] = Variable<String>(communityId);
    map['mode'] = Variable<String>(mode);
    map['report_version_id'] = Variable<String>(reportVersionId);
    map['status'] = Variable<String>(status);
    map['snapshot_household_count'] = Variable<int>(snapshotHouseholdCount);
    map['confirmed_household_count'] = Variable<int>(confirmedHouseholdCount);
    map['version'] = Variable<int>(version);
    if (!nullToAbsent || openedAtUtc != null) {
      map['opened_at_utc'] = Variable<DateTime>(openedAtUtc);
    }
    return map;
  }

  ScopedCyclesCompanion toCompanion(bool nullToAbsent) {
    return ScopedCyclesCompanion(
      id: Value(id),
      accountId: Value(accountId),
      communityId: Value(communityId),
      mode: Value(mode),
      reportVersionId: Value(reportVersionId),
      status: Value(status),
      snapshotHouseholdCount: Value(snapshotHouseholdCount),
      confirmedHouseholdCount: Value(confirmedHouseholdCount),
      version: Value(version),
      openedAtUtc: openedAtUtc == null && nullToAbsent
          ? const Value.absent()
          : Value(openedAtUtc),
    );
  }

  factory ScopedCycle.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ScopedCycle(
      id: serializer.fromJson<String>(json['id']),
      accountId: serializer.fromJson<String>(json['accountId']),
      communityId: serializer.fromJson<String>(json['communityId']),
      mode: serializer.fromJson<String>(json['mode']),
      reportVersionId: serializer.fromJson<String>(json['reportVersionId']),
      status: serializer.fromJson<String>(json['status']),
      snapshotHouseholdCount: serializer.fromJson<int>(
        json['snapshotHouseholdCount'],
      ),
      confirmedHouseholdCount: serializer.fromJson<int>(
        json['confirmedHouseholdCount'],
      ),
      version: serializer.fromJson<int>(json['version']),
      openedAtUtc: serializer.fromJson<DateTime?>(json['openedAtUtc']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'accountId': serializer.toJson<String>(accountId),
      'communityId': serializer.toJson<String>(communityId),
      'mode': serializer.toJson<String>(mode),
      'reportVersionId': serializer.toJson<String>(reportVersionId),
      'status': serializer.toJson<String>(status),
      'snapshotHouseholdCount': serializer.toJson<int>(snapshotHouseholdCount),
      'confirmedHouseholdCount': serializer.toJson<int>(
        confirmedHouseholdCount,
      ),
      'version': serializer.toJson<int>(version),
      'openedAtUtc': serializer.toJson<DateTime?>(openedAtUtc),
    };
  }

  ScopedCycle copyWith({
    String? id,
    String? accountId,
    String? communityId,
    String? mode,
    String? reportVersionId,
    String? status,
    int? snapshotHouseholdCount,
    int? confirmedHouseholdCount,
    int? version,
    Value<DateTime?> openedAtUtc = const Value.absent(),
  }) => ScopedCycle(
    id: id ?? this.id,
    accountId: accountId ?? this.accountId,
    communityId: communityId ?? this.communityId,
    mode: mode ?? this.mode,
    reportVersionId: reportVersionId ?? this.reportVersionId,
    status: status ?? this.status,
    snapshotHouseholdCount:
        snapshotHouseholdCount ?? this.snapshotHouseholdCount,
    confirmedHouseholdCount:
        confirmedHouseholdCount ?? this.confirmedHouseholdCount,
    version: version ?? this.version,
    openedAtUtc: openedAtUtc.present ? openedAtUtc.value : this.openedAtUtc,
  );
  ScopedCycle copyWithCompanion(ScopedCyclesCompanion data) {
    return ScopedCycle(
      id: data.id.present ? data.id.value : this.id,
      accountId: data.accountId.present ? data.accountId.value : this.accountId,
      communityId: data.communityId.present
          ? data.communityId.value
          : this.communityId,
      mode: data.mode.present ? data.mode.value : this.mode,
      reportVersionId: data.reportVersionId.present
          ? data.reportVersionId.value
          : this.reportVersionId,
      status: data.status.present ? data.status.value : this.status,
      snapshotHouseholdCount: data.snapshotHouseholdCount.present
          ? data.snapshotHouseholdCount.value
          : this.snapshotHouseholdCount,
      confirmedHouseholdCount: data.confirmedHouseholdCount.present
          ? data.confirmedHouseholdCount.value
          : this.confirmedHouseholdCount,
      version: data.version.present ? data.version.value : this.version,
      openedAtUtc: data.openedAtUtc.present
          ? data.openedAtUtc.value
          : this.openedAtUtc,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ScopedCycle(')
          ..write('id: $id, ')
          ..write('accountId: $accountId, ')
          ..write('communityId: $communityId, ')
          ..write('mode: $mode, ')
          ..write('reportVersionId: $reportVersionId, ')
          ..write('status: $status, ')
          ..write('snapshotHouseholdCount: $snapshotHouseholdCount, ')
          ..write('confirmedHouseholdCount: $confirmedHouseholdCount, ')
          ..write('version: $version, ')
          ..write('openedAtUtc: $openedAtUtc')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    accountId,
    communityId,
    mode,
    reportVersionId,
    status,
    snapshotHouseholdCount,
    confirmedHouseholdCount,
    version,
    openedAtUtc,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ScopedCycle &&
          other.id == this.id &&
          other.accountId == this.accountId &&
          other.communityId == this.communityId &&
          other.mode == this.mode &&
          other.reportVersionId == this.reportVersionId &&
          other.status == this.status &&
          other.snapshotHouseholdCount == this.snapshotHouseholdCount &&
          other.confirmedHouseholdCount == this.confirmedHouseholdCount &&
          other.version == this.version &&
          other.openedAtUtc == this.openedAtUtc);
}

class ScopedCyclesCompanion extends UpdateCompanion<ScopedCycle> {
  final Value<String> id;
  final Value<String> accountId;
  final Value<String> communityId;
  final Value<String> mode;
  final Value<String> reportVersionId;
  final Value<String> status;
  final Value<int> snapshotHouseholdCount;
  final Value<int> confirmedHouseholdCount;
  final Value<int> version;
  final Value<DateTime?> openedAtUtc;
  final Value<int> rowid;
  const ScopedCyclesCompanion({
    this.id = const Value.absent(),
    this.accountId = const Value.absent(),
    this.communityId = const Value.absent(),
    this.mode = const Value.absent(),
    this.reportVersionId = const Value.absent(),
    this.status = const Value.absent(),
    this.snapshotHouseholdCount = const Value.absent(),
    this.confirmedHouseholdCount = const Value.absent(),
    this.version = const Value.absent(),
    this.openedAtUtc = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ScopedCyclesCompanion.insert({
    required String id,
    required String accountId,
    required String communityId,
    required String mode,
    required String reportVersionId,
    required String status,
    required int snapshotHouseholdCount,
    required int confirmedHouseholdCount,
    required int version,
    this.openedAtUtc = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       accountId = Value(accountId),
       communityId = Value(communityId),
       mode = Value(mode),
       reportVersionId = Value(reportVersionId),
       status = Value(status),
       snapshotHouseholdCount = Value(snapshotHouseholdCount),
       confirmedHouseholdCount = Value(confirmedHouseholdCount),
       version = Value(version);
  static Insertable<ScopedCycle> custom({
    Expression<String>? id,
    Expression<String>? accountId,
    Expression<String>? communityId,
    Expression<String>? mode,
    Expression<String>? reportVersionId,
    Expression<String>? status,
    Expression<int>? snapshotHouseholdCount,
    Expression<int>? confirmedHouseholdCount,
    Expression<int>? version,
    Expression<DateTime>? openedAtUtc,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (accountId != null) 'account_id': accountId,
      if (communityId != null) 'community_id': communityId,
      if (mode != null) 'mode': mode,
      if (reportVersionId != null) 'report_version_id': reportVersionId,
      if (status != null) 'status': status,
      if (snapshotHouseholdCount != null)
        'snapshot_household_count': snapshotHouseholdCount,
      if (confirmedHouseholdCount != null)
        'confirmed_household_count': confirmedHouseholdCount,
      if (version != null) 'version': version,
      if (openedAtUtc != null) 'opened_at_utc': openedAtUtc,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ScopedCyclesCompanion copyWith({
    Value<String>? id,
    Value<String>? accountId,
    Value<String>? communityId,
    Value<String>? mode,
    Value<String>? reportVersionId,
    Value<String>? status,
    Value<int>? snapshotHouseholdCount,
    Value<int>? confirmedHouseholdCount,
    Value<int>? version,
    Value<DateTime?>? openedAtUtc,
    Value<int>? rowid,
  }) {
    return ScopedCyclesCompanion(
      id: id ?? this.id,
      accountId: accountId ?? this.accountId,
      communityId: communityId ?? this.communityId,
      mode: mode ?? this.mode,
      reportVersionId: reportVersionId ?? this.reportVersionId,
      status: status ?? this.status,
      snapshotHouseholdCount:
          snapshotHouseholdCount ?? this.snapshotHouseholdCount,
      confirmedHouseholdCount:
          confirmedHouseholdCount ?? this.confirmedHouseholdCount,
      version: version ?? this.version,
      openedAtUtc: openedAtUtc ?? this.openedAtUtc,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (accountId.present) {
      map['account_id'] = Variable<String>(accountId.value);
    }
    if (communityId.present) {
      map['community_id'] = Variable<String>(communityId.value);
    }
    if (mode.present) {
      map['mode'] = Variable<String>(mode.value);
    }
    if (reportVersionId.present) {
      map['report_version_id'] = Variable<String>(reportVersionId.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (snapshotHouseholdCount.present) {
      map['snapshot_household_count'] = Variable<int>(
        snapshotHouseholdCount.value,
      );
    }
    if (confirmedHouseholdCount.present) {
      map['confirmed_household_count'] = Variable<int>(
        confirmedHouseholdCount.value,
      );
    }
    if (version.present) {
      map['version'] = Variable<int>(version.value);
    }
    if (openedAtUtc.present) {
      map['opened_at_utc'] = Variable<DateTime>(openedAtUtc.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ScopedCyclesCompanion(')
          ..write('id: $id, ')
          ..write('accountId: $accountId, ')
          ..write('communityId: $communityId, ')
          ..write('mode: $mode, ')
          ..write('reportVersionId: $reportVersionId, ')
          ..write('status: $status, ')
          ..write('snapshotHouseholdCount: $snapshotHouseholdCount, ')
          ..write('confirmedHouseholdCount: $confirmedHouseholdCount, ')
          ..write('version: $version, ')
          ..write('openedAtUtc: $openedAtUtc, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ScopedOperationsTable extends ScopedOperations
    with TableInfo<$ScopedOperationsTable, ScopedOperation> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ScopedOperationsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _accountIdMeta = const VerificationMeta(
    'accountId',
  );
  @override
  late final GeneratedColumn<String> accountId = GeneratedColumn<String>(
    'account_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _communityIdMeta = const VerificationMeta(
    'communityId',
  );
  @override
  late final GeneratedColumn<String> communityId = GeneratedColumn<String>(
    'community_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _modeMeta = const VerificationMeta('mode');
  @override
  late final GeneratedColumn<String> mode = GeneratedColumn<String>(
    'mode',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _volcanoIdMeta = const VerificationMeta(
    'volcanoId',
  );
  @override
  late final GeneratedColumn<String> volcanoId = GeneratedColumn<String>(
    'volcano_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _authorityRefMeta = const VerificationMeta(
    'authorityRef',
  );
  @override
  late final GeneratedColumn<String> authorityRef = GeneratedColumn<String>(
    'authority_ref',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _authoritySourceMeta = const VerificationMeta(
    'authoritySource',
  );
  @override
  late final GeneratedColumn<String> authoritySource = GeneratedColumn<String>(
    'authority_source',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _statusMeta = const VerificationMeta('status');
  @override
  late final GeneratedColumn<String> status = GeneratedColumn<String>(
    'status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _targetPersonCountMeta = const VerificationMeta(
    'targetPersonCount',
  );
  @override
  late final GeneratedColumn<int> targetPersonCount = GeneratedColumn<int>(
    'target_person_count',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _verifiedCountMeta = const VerificationMeta(
    'verifiedCount',
  );
  @override
  late final GeneratedColumn<int> verifiedCount = GeneratedColumn<int>(
    'verified_count',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _conflictCountMeta = const VerificationMeta(
    'conflictCount',
  );
  @override
  late final GeneratedColumn<int> conflictCount = GeneratedColumn<int>(
    'conflict_count',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _versionMeta = const VerificationMeta(
    'version',
  );
  @override
  late final GeneratedColumn<int> version = GeneratedColumn<int>(
    'version',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _issuedAtUtcMeta = const VerificationMeta(
    'issuedAtUtc',
  );
  @override
  late final GeneratedColumn<DateTime> issuedAtUtc = GeneratedColumn<DateTime>(
    'issued_at_utc',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    accountId,
    communityId,
    mode,
    volcanoId,
    authorityRef,
    authoritySource,
    status,
    targetPersonCount,
    verifiedCount,
    conflictCount,
    version,
    issuedAtUtc,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'scoped_operations';
  @override
  VerificationContext validateIntegrity(
    Insertable<ScopedOperation> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('account_id')) {
      context.handle(
        _accountIdMeta,
        accountId.isAcceptableOrUnknown(data['account_id']!, _accountIdMeta),
      );
    } else if (isInserting) {
      context.missing(_accountIdMeta);
    }
    if (data.containsKey('community_id')) {
      context.handle(
        _communityIdMeta,
        communityId.isAcceptableOrUnknown(
          data['community_id']!,
          _communityIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_communityIdMeta);
    }
    if (data.containsKey('mode')) {
      context.handle(
        _modeMeta,
        mode.isAcceptableOrUnknown(data['mode']!, _modeMeta),
      );
    } else if (isInserting) {
      context.missing(_modeMeta);
    }
    if (data.containsKey('volcano_id')) {
      context.handle(
        _volcanoIdMeta,
        volcanoId.isAcceptableOrUnknown(data['volcano_id']!, _volcanoIdMeta),
      );
    } else if (isInserting) {
      context.missing(_volcanoIdMeta);
    }
    if (data.containsKey('authority_ref')) {
      context.handle(
        _authorityRefMeta,
        authorityRef.isAcceptableOrUnknown(
          data['authority_ref']!,
          _authorityRefMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_authorityRefMeta);
    }
    if (data.containsKey('authority_source')) {
      context.handle(
        _authoritySourceMeta,
        authoritySource.isAcceptableOrUnknown(
          data['authority_source']!,
          _authoritySourceMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_authoritySourceMeta);
    }
    if (data.containsKey('status')) {
      context.handle(
        _statusMeta,
        status.isAcceptableOrUnknown(data['status']!, _statusMeta),
      );
    } else if (isInserting) {
      context.missing(_statusMeta);
    }
    if (data.containsKey('target_person_count')) {
      context.handle(
        _targetPersonCountMeta,
        targetPersonCount.isAcceptableOrUnknown(
          data['target_person_count']!,
          _targetPersonCountMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_targetPersonCountMeta);
    }
    if (data.containsKey('verified_count')) {
      context.handle(
        _verifiedCountMeta,
        verifiedCount.isAcceptableOrUnknown(
          data['verified_count']!,
          _verifiedCountMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_verifiedCountMeta);
    }
    if (data.containsKey('conflict_count')) {
      context.handle(
        _conflictCountMeta,
        conflictCount.isAcceptableOrUnknown(
          data['conflict_count']!,
          _conflictCountMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_conflictCountMeta);
    }
    if (data.containsKey('version')) {
      context.handle(
        _versionMeta,
        version.isAcceptableOrUnknown(data['version']!, _versionMeta),
      );
    } else if (isInserting) {
      context.missing(_versionMeta);
    }
    if (data.containsKey('issued_at_utc')) {
      context.handle(
        _issuedAtUtcMeta,
        issuedAtUtc.isAcceptableOrUnknown(
          data['issued_at_utc']!,
          _issuedAtUtcMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {accountId, mode, id};
  @override
  ScopedOperation map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ScopedOperation(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      accountId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}account_id'],
      )!,
      communityId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}community_id'],
      )!,
      mode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mode'],
      )!,
      volcanoId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}volcano_id'],
      )!,
      authorityRef: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}authority_ref'],
      )!,
      authoritySource: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}authority_source'],
      )!,
      status: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}status'],
      )!,
      targetPersonCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}target_person_count'],
      )!,
      verifiedCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}verified_count'],
      )!,
      conflictCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}conflict_count'],
      )!,
      version: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}version'],
      )!,
      issuedAtUtc: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}issued_at_utc'],
      ),
    );
  }

  @override
  $ScopedOperationsTable createAlias(String alias) {
    return $ScopedOperationsTable(attachedDatabase, alias);
  }
}

class ScopedOperation extends DataClass implements Insertable<ScopedOperation> {
  final String id;
  final String accountId;
  final String communityId;
  final String mode;
  final String volcanoId;
  final String authorityRef;
  final String authoritySource;
  final String status;
  final int targetPersonCount;
  final int verifiedCount;
  final int conflictCount;
  final int version;
  final DateTime? issuedAtUtc;
  const ScopedOperation({
    required this.id,
    required this.accountId,
    required this.communityId,
    required this.mode,
    required this.volcanoId,
    required this.authorityRef,
    required this.authoritySource,
    required this.status,
    required this.targetPersonCount,
    required this.verifiedCount,
    required this.conflictCount,
    required this.version,
    this.issuedAtUtc,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['account_id'] = Variable<String>(accountId);
    map['community_id'] = Variable<String>(communityId);
    map['mode'] = Variable<String>(mode);
    map['volcano_id'] = Variable<String>(volcanoId);
    map['authority_ref'] = Variable<String>(authorityRef);
    map['authority_source'] = Variable<String>(authoritySource);
    map['status'] = Variable<String>(status);
    map['target_person_count'] = Variable<int>(targetPersonCount);
    map['verified_count'] = Variable<int>(verifiedCount);
    map['conflict_count'] = Variable<int>(conflictCount);
    map['version'] = Variable<int>(version);
    if (!nullToAbsent || issuedAtUtc != null) {
      map['issued_at_utc'] = Variable<DateTime>(issuedAtUtc);
    }
    return map;
  }

  ScopedOperationsCompanion toCompanion(bool nullToAbsent) {
    return ScopedOperationsCompanion(
      id: Value(id),
      accountId: Value(accountId),
      communityId: Value(communityId),
      mode: Value(mode),
      volcanoId: Value(volcanoId),
      authorityRef: Value(authorityRef),
      authoritySource: Value(authoritySource),
      status: Value(status),
      targetPersonCount: Value(targetPersonCount),
      verifiedCount: Value(verifiedCount),
      conflictCount: Value(conflictCount),
      version: Value(version),
      issuedAtUtc: issuedAtUtc == null && nullToAbsent
          ? const Value.absent()
          : Value(issuedAtUtc),
    );
  }

  factory ScopedOperation.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ScopedOperation(
      id: serializer.fromJson<String>(json['id']),
      accountId: serializer.fromJson<String>(json['accountId']),
      communityId: serializer.fromJson<String>(json['communityId']),
      mode: serializer.fromJson<String>(json['mode']),
      volcanoId: serializer.fromJson<String>(json['volcanoId']),
      authorityRef: serializer.fromJson<String>(json['authorityRef']),
      authoritySource: serializer.fromJson<String>(json['authoritySource']),
      status: serializer.fromJson<String>(json['status']),
      targetPersonCount: serializer.fromJson<int>(json['targetPersonCount']),
      verifiedCount: serializer.fromJson<int>(json['verifiedCount']),
      conflictCount: serializer.fromJson<int>(json['conflictCount']),
      version: serializer.fromJson<int>(json['version']),
      issuedAtUtc: serializer.fromJson<DateTime?>(json['issuedAtUtc']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'accountId': serializer.toJson<String>(accountId),
      'communityId': serializer.toJson<String>(communityId),
      'mode': serializer.toJson<String>(mode),
      'volcanoId': serializer.toJson<String>(volcanoId),
      'authorityRef': serializer.toJson<String>(authorityRef),
      'authoritySource': serializer.toJson<String>(authoritySource),
      'status': serializer.toJson<String>(status),
      'targetPersonCount': serializer.toJson<int>(targetPersonCount),
      'verifiedCount': serializer.toJson<int>(verifiedCount),
      'conflictCount': serializer.toJson<int>(conflictCount),
      'version': serializer.toJson<int>(version),
      'issuedAtUtc': serializer.toJson<DateTime?>(issuedAtUtc),
    };
  }

  ScopedOperation copyWith({
    String? id,
    String? accountId,
    String? communityId,
    String? mode,
    String? volcanoId,
    String? authorityRef,
    String? authoritySource,
    String? status,
    int? targetPersonCount,
    int? verifiedCount,
    int? conflictCount,
    int? version,
    Value<DateTime?> issuedAtUtc = const Value.absent(),
  }) => ScopedOperation(
    id: id ?? this.id,
    accountId: accountId ?? this.accountId,
    communityId: communityId ?? this.communityId,
    mode: mode ?? this.mode,
    volcanoId: volcanoId ?? this.volcanoId,
    authorityRef: authorityRef ?? this.authorityRef,
    authoritySource: authoritySource ?? this.authoritySource,
    status: status ?? this.status,
    targetPersonCount: targetPersonCount ?? this.targetPersonCount,
    verifiedCount: verifiedCount ?? this.verifiedCount,
    conflictCount: conflictCount ?? this.conflictCount,
    version: version ?? this.version,
    issuedAtUtc: issuedAtUtc.present ? issuedAtUtc.value : this.issuedAtUtc,
  );
  ScopedOperation copyWithCompanion(ScopedOperationsCompanion data) {
    return ScopedOperation(
      id: data.id.present ? data.id.value : this.id,
      accountId: data.accountId.present ? data.accountId.value : this.accountId,
      communityId: data.communityId.present
          ? data.communityId.value
          : this.communityId,
      mode: data.mode.present ? data.mode.value : this.mode,
      volcanoId: data.volcanoId.present ? data.volcanoId.value : this.volcanoId,
      authorityRef: data.authorityRef.present
          ? data.authorityRef.value
          : this.authorityRef,
      authoritySource: data.authoritySource.present
          ? data.authoritySource.value
          : this.authoritySource,
      status: data.status.present ? data.status.value : this.status,
      targetPersonCount: data.targetPersonCount.present
          ? data.targetPersonCount.value
          : this.targetPersonCount,
      verifiedCount: data.verifiedCount.present
          ? data.verifiedCount.value
          : this.verifiedCount,
      conflictCount: data.conflictCount.present
          ? data.conflictCount.value
          : this.conflictCount,
      version: data.version.present ? data.version.value : this.version,
      issuedAtUtc: data.issuedAtUtc.present
          ? data.issuedAtUtc.value
          : this.issuedAtUtc,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ScopedOperation(')
          ..write('id: $id, ')
          ..write('accountId: $accountId, ')
          ..write('communityId: $communityId, ')
          ..write('mode: $mode, ')
          ..write('volcanoId: $volcanoId, ')
          ..write('authorityRef: $authorityRef, ')
          ..write('authoritySource: $authoritySource, ')
          ..write('status: $status, ')
          ..write('targetPersonCount: $targetPersonCount, ')
          ..write('verifiedCount: $verifiedCount, ')
          ..write('conflictCount: $conflictCount, ')
          ..write('version: $version, ')
          ..write('issuedAtUtc: $issuedAtUtc')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    accountId,
    communityId,
    mode,
    volcanoId,
    authorityRef,
    authoritySource,
    status,
    targetPersonCount,
    verifiedCount,
    conflictCount,
    version,
    issuedAtUtc,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ScopedOperation &&
          other.id == this.id &&
          other.accountId == this.accountId &&
          other.communityId == this.communityId &&
          other.mode == this.mode &&
          other.volcanoId == this.volcanoId &&
          other.authorityRef == this.authorityRef &&
          other.authoritySource == this.authoritySource &&
          other.status == this.status &&
          other.targetPersonCount == this.targetPersonCount &&
          other.verifiedCount == this.verifiedCount &&
          other.conflictCount == this.conflictCount &&
          other.version == this.version &&
          other.issuedAtUtc == this.issuedAtUtc);
}

class ScopedOperationsCompanion extends UpdateCompanion<ScopedOperation> {
  final Value<String> id;
  final Value<String> accountId;
  final Value<String> communityId;
  final Value<String> mode;
  final Value<String> volcanoId;
  final Value<String> authorityRef;
  final Value<String> authoritySource;
  final Value<String> status;
  final Value<int> targetPersonCount;
  final Value<int> verifiedCount;
  final Value<int> conflictCount;
  final Value<int> version;
  final Value<DateTime?> issuedAtUtc;
  final Value<int> rowid;
  const ScopedOperationsCompanion({
    this.id = const Value.absent(),
    this.accountId = const Value.absent(),
    this.communityId = const Value.absent(),
    this.mode = const Value.absent(),
    this.volcanoId = const Value.absent(),
    this.authorityRef = const Value.absent(),
    this.authoritySource = const Value.absent(),
    this.status = const Value.absent(),
    this.targetPersonCount = const Value.absent(),
    this.verifiedCount = const Value.absent(),
    this.conflictCount = const Value.absent(),
    this.version = const Value.absent(),
    this.issuedAtUtc = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ScopedOperationsCompanion.insert({
    required String id,
    required String accountId,
    required String communityId,
    required String mode,
    required String volcanoId,
    required String authorityRef,
    required String authoritySource,
    required String status,
    required int targetPersonCount,
    required int verifiedCount,
    required int conflictCount,
    required int version,
    this.issuedAtUtc = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       accountId = Value(accountId),
       communityId = Value(communityId),
       mode = Value(mode),
       volcanoId = Value(volcanoId),
       authorityRef = Value(authorityRef),
       authoritySource = Value(authoritySource),
       status = Value(status),
       targetPersonCount = Value(targetPersonCount),
       verifiedCount = Value(verifiedCount),
       conflictCount = Value(conflictCount),
       version = Value(version);
  static Insertable<ScopedOperation> custom({
    Expression<String>? id,
    Expression<String>? accountId,
    Expression<String>? communityId,
    Expression<String>? mode,
    Expression<String>? volcanoId,
    Expression<String>? authorityRef,
    Expression<String>? authoritySource,
    Expression<String>? status,
    Expression<int>? targetPersonCount,
    Expression<int>? verifiedCount,
    Expression<int>? conflictCount,
    Expression<int>? version,
    Expression<DateTime>? issuedAtUtc,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (accountId != null) 'account_id': accountId,
      if (communityId != null) 'community_id': communityId,
      if (mode != null) 'mode': mode,
      if (volcanoId != null) 'volcano_id': volcanoId,
      if (authorityRef != null) 'authority_ref': authorityRef,
      if (authoritySource != null) 'authority_source': authoritySource,
      if (status != null) 'status': status,
      if (targetPersonCount != null) 'target_person_count': targetPersonCount,
      if (verifiedCount != null) 'verified_count': verifiedCount,
      if (conflictCount != null) 'conflict_count': conflictCount,
      if (version != null) 'version': version,
      if (issuedAtUtc != null) 'issued_at_utc': issuedAtUtc,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ScopedOperationsCompanion copyWith({
    Value<String>? id,
    Value<String>? accountId,
    Value<String>? communityId,
    Value<String>? mode,
    Value<String>? volcanoId,
    Value<String>? authorityRef,
    Value<String>? authoritySource,
    Value<String>? status,
    Value<int>? targetPersonCount,
    Value<int>? verifiedCount,
    Value<int>? conflictCount,
    Value<int>? version,
    Value<DateTime?>? issuedAtUtc,
    Value<int>? rowid,
  }) {
    return ScopedOperationsCompanion(
      id: id ?? this.id,
      accountId: accountId ?? this.accountId,
      communityId: communityId ?? this.communityId,
      mode: mode ?? this.mode,
      volcanoId: volcanoId ?? this.volcanoId,
      authorityRef: authorityRef ?? this.authorityRef,
      authoritySource: authoritySource ?? this.authoritySource,
      status: status ?? this.status,
      targetPersonCount: targetPersonCount ?? this.targetPersonCount,
      verifiedCount: verifiedCount ?? this.verifiedCount,
      conflictCount: conflictCount ?? this.conflictCount,
      version: version ?? this.version,
      issuedAtUtc: issuedAtUtc ?? this.issuedAtUtc,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (accountId.present) {
      map['account_id'] = Variable<String>(accountId.value);
    }
    if (communityId.present) {
      map['community_id'] = Variable<String>(communityId.value);
    }
    if (mode.present) {
      map['mode'] = Variable<String>(mode.value);
    }
    if (volcanoId.present) {
      map['volcano_id'] = Variable<String>(volcanoId.value);
    }
    if (authorityRef.present) {
      map['authority_ref'] = Variable<String>(authorityRef.value);
    }
    if (authoritySource.present) {
      map['authority_source'] = Variable<String>(authoritySource.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (targetPersonCount.present) {
      map['target_person_count'] = Variable<int>(targetPersonCount.value);
    }
    if (verifiedCount.present) {
      map['verified_count'] = Variable<int>(verifiedCount.value);
    }
    if (conflictCount.present) {
      map['conflict_count'] = Variable<int>(conflictCount.value);
    }
    if (version.present) {
      map['version'] = Variable<int>(version.value);
    }
    if (issuedAtUtc.present) {
      map['issued_at_utc'] = Variable<DateTime>(issuedAtUtc.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ScopedOperationsCompanion(')
          ..write('id: $id, ')
          ..write('accountId: $accountId, ')
          ..write('communityId: $communityId, ')
          ..write('mode: $mode, ')
          ..write('volcanoId: $volcanoId, ')
          ..write('authorityRef: $authorityRef, ')
          ..write('authoritySource: $authoritySource, ')
          ..write('status: $status, ')
          ..write('targetPersonCount: $targetPersonCount, ')
          ..write('verifiedCount: $verifiedCount, ')
          ..write('conflictCount: $conflictCount, ')
          ..write('version: $version, ')
          ..write('issuedAtUtc: $issuedAtUtc, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ScopedHouseholdsTable extends ScopedHouseholds
    with TableInfo<$ScopedHouseholdsTable, ScopedHousehold> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ScopedHouseholdsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _accountIdMeta = const VerificationMeta(
    'accountId',
  );
  @override
  late final GeneratedColumn<String> accountId = GeneratedColumn<String>(
    'account_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _communityIdMeta = const VerificationMeta(
    'communityId',
  );
  @override
  late final GeneratedColumn<String> communityId = GeneratedColumn<String>(
    'community_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _modeMeta = const VerificationMeta('mode');
  @override
  late final GeneratedColumn<String> mode = GeneratedColumn<String>(
    'mode',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _areaIdMeta = const VerificationMeta('areaId');
  @override
  late final GeneratedColumn<String> areaId = GeneratedColumn<String>(
    'area_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _areaLabelMeta = const VerificationMeta(
    'areaLabel',
  );
  @override
  late final GeneratedColumn<String> areaLabel = GeneratedColumn<String>(
    'area_label',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _localCodeMeta = const VerificationMeta(
    'localCode',
  );
  @override
  late final GeneratedColumn<String> localCode = GeneratedColumn<String>(
    'local_code',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _memberCountMeta = const VerificationMeta(
    'memberCount',
  );
  @override
  late final GeneratedColumn<int> memberCount = GeneratedColumn<int>(
    'member_count',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _acknowledgedCurrentCycleMeta =
      const VerificationMeta('acknowledgedCurrentCycle');
  @override
  late final GeneratedColumn<bool> acknowledgedCurrentCycle =
      GeneratedColumn<bool>(
        'acknowledged_current_cycle',
        aliasedName,
        false,
        type: DriftSqlType.bool,
        requiredDuringInsert: false,
        defaultConstraints: GeneratedColumn.constraintIsAlways(
          'CHECK ("acknowledged_current_cycle" IN (0, 1))',
        ),
        defaultValue: const Constant(false),
      );
  static const VerificationMeta _versionMeta = const VerificationMeta(
    'version',
  );
  @override
  late final GeneratedColumn<int> version = GeneratedColumn<int>(
    'version',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    accountId,
    communityId,
    mode,
    areaId,
    areaLabel,
    localCode,
    memberCount,
    acknowledgedCurrentCycle,
    version,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'scoped_households';
  @override
  VerificationContext validateIntegrity(
    Insertable<ScopedHousehold> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('account_id')) {
      context.handle(
        _accountIdMeta,
        accountId.isAcceptableOrUnknown(data['account_id']!, _accountIdMeta),
      );
    } else if (isInserting) {
      context.missing(_accountIdMeta);
    }
    if (data.containsKey('community_id')) {
      context.handle(
        _communityIdMeta,
        communityId.isAcceptableOrUnknown(
          data['community_id']!,
          _communityIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_communityIdMeta);
    }
    if (data.containsKey('mode')) {
      context.handle(
        _modeMeta,
        mode.isAcceptableOrUnknown(data['mode']!, _modeMeta),
      );
    } else if (isInserting) {
      context.missing(_modeMeta);
    }
    if (data.containsKey('area_id')) {
      context.handle(
        _areaIdMeta,
        areaId.isAcceptableOrUnknown(data['area_id']!, _areaIdMeta),
      );
    } else if (isInserting) {
      context.missing(_areaIdMeta);
    }
    if (data.containsKey('area_label')) {
      context.handle(
        _areaLabelMeta,
        areaLabel.isAcceptableOrUnknown(data['area_label']!, _areaLabelMeta),
      );
    } else if (isInserting) {
      context.missing(_areaLabelMeta);
    }
    if (data.containsKey('local_code')) {
      context.handle(
        _localCodeMeta,
        localCode.isAcceptableOrUnknown(data['local_code']!, _localCodeMeta),
      );
    } else if (isInserting) {
      context.missing(_localCodeMeta);
    }
    if (data.containsKey('member_count')) {
      context.handle(
        _memberCountMeta,
        memberCount.isAcceptableOrUnknown(
          data['member_count']!,
          _memberCountMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_memberCountMeta);
    }
    if (data.containsKey('acknowledged_current_cycle')) {
      context.handle(
        _acknowledgedCurrentCycleMeta,
        acknowledgedCurrentCycle.isAcceptableOrUnknown(
          data['acknowledged_current_cycle']!,
          _acknowledgedCurrentCycleMeta,
        ),
      );
    }
    if (data.containsKey('version')) {
      context.handle(
        _versionMeta,
        version.isAcceptableOrUnknown(data['version']!, _versionMeta),
      );
    } else if (isInserting) {
      context.missing(_versionMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {accountId, mode, id};
  @override
  ScopedHousehold map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ScopedHousehold(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      accountId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}account_id'],
      )!,
      communityId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}community_id'],
      )!,
      mode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mode'],
      )!,
      areaId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}area_id'],
      )!,
      areaLabel: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}area_label'],
      )!,
      localCode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}local_code'],
      )!,
      memberCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}member_count'],
      )!,
      acknowledgedCurrentCycle: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}acknowledged_current_cycle'],
      )!,
      version: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}version'],
      )!,
    );
  }

  @override
  $ScopedHouseholdsTable createAlias(String alias) {
    return $ScopedHouseholdsTable(attachedDatabase, alias);
  }
}

class ScopedHousehold extends DataClass implements Insertable<ScopedHousehold> {
  final String id;
  final String accountId;
  final String communityId;
  final String mode;
  final String areaId;
  final String areaLabel;
  final String localCode;
  final int memberCount;
  final bool acknowledgedCurrentCycle;
  final int version;
  const ScopedHousehold({
    required this.id,
    required this.accountId,
    required this.communityId,
    required this.mode,
    required this.areaId,
    required this.areaLabel,
    required this.localCode,
    required this.memberCount,
    required this.acknowledgedCurrentCycle,
    required this.version,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['account_id'] = Variable<String>(accountId);
    map['community_id'] = Variable<String>(communityId);
    map['mode'] = Variable<String>(mode);
    map['area_id'] = Variable<String>(areaId);
    map['area_label'] = Variable<String>(areaLabel);
    map['local_code'] = Variable<String>(localCode);
    map['member_count'] = Variable<int>(memberCount);
    map['acknowledged_current_cycle'] = Variable<bool>(
      acknowledgedCurrentCycle,
    );
    map['version'] = Variable<int>(version);
    return map;
  }

  ScopedHouseholdsCompanion toCompanion(bool nullToAbsent) {
    return ScopedHouseholdsCompanion(
      id: Value(id),
      accountId: Value(accountId),
      communityId: Value(communityId),
      mode: Value(mode),
      areaId: Value(areaId),
      areaLabel: Value(areaLabel),
      localCode: Value(localCode),
      memberCount: Value(memberCount),
      acknowledgedCurrentCycle: Value(acknowledgedCurrentCycle),
      version: Value(version),
    );
  }

  factory ScopedHousehold.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ScopedHousehold(
      id: serializer.fromJson<String>(json['id']),
      accountId: serializer.fromJson<String>(json['accountId']),
      communityId: serializer.fromJson<String>(json['communityId']),
      mode: serializer.fromJson<String>(json['mode']),
      areaId: serializer.fromJson<String>(json['areaId']),
      areaLabel: serializer.fromJson<String>(json['areaLabel']),
      localCode: serializer.fromJson<String>(json['localCode']),
      memberCount: serializer.fromJson<int>(json['memberCount']),
      acknowledgedCurrentCycle: serializer.fromJson<bool>(
        json['acknowledgedCurrentCycle'],
      ),
      version: serializer.fromJson<int>(json['version']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'accountId': serializer.toJson<String>(accountId),
      'communityId': serializer.toJson<String>(communityId),
      'mode': serializer.toJson<String>(mode),
      'areaId': serializer.toJson<String>(areaId),
      'areaLabel': serializer.toJson<String>(areaLabel),
      'localCode': serializer.toJson<String>(localCode),
      'memberCount': serializer.toJson<int>(memberCount),
      'acknowledgedCurrentCycle': serializer.toJson<bool>(
        acknowledgedCurrentCycle,
      ),
      'version': serializer.toJson<int>(version),
    };
  }

  ScopedHousehold copyWith({
    String? id,
    String? accountId,
    String? communityId,
    String? mode,
    String? areaId,
    String? areaLabel,
    String? localCode,
    int? memberCount,
    bool? acknowledgedCurrentCycle,
    int? version,
  }) => ScopedHousehold(
    id: id ?? this.id,
    accountId: accountId ?? this.accountId,
    communityId: communityId ?? this.communityId,
    mode: mode ?? this.mode,
    areaId: areaId ?? this.areaId,
    areaLabel: areaLabel ?? this.areaLabel,
    localCode: localCode ?? this.localCode,
    memberCount: memberCount ?? this.memberCount,
    acknowledgedCurrentCycle:
        acknowledgedCurrentCycle ?? this.acknowledgedCurrentCycle,
    version: version ?? this.version,
  );
  ScopedHousehold copyWithCompanion(ScopedHouseholdsCompanion data) {
    return ScopedHousehold(
      id: data.id.present ? data.id.value : this.id,
      accountId: data.accountId.present ? data.accountId.value : this.accountId,
      communityId: data.communityId.present
          ? data.communityId.value
          : this.communityId,
      mode: data.mode.present ? data.mode.value : this.mode,
      areaId: data.areaId.present ? data.areaId.value : this.areaId,
      areaLabel: data.areaLabel.present ? data.areaLabel.value : this.areaLabel,
      localCode: data.localCode.present ? data.localCode.value : this.localCode,
      memberCount: data.memberCount.present
          ? data.memberCount.value
          : this.memberCount,
      acknowledgedCurrentCycle: data.acknowledgedCurrentCycle.present
          ? data.acknowledgedCurrentCycle.value
          : this.acknowledgedCurrentCycle,
      version: data.version.present ? data.version.value : this.version,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ScopedHousehold(')
          ..write('id: $id, ')
          ..write('accountId: $accountId, ')
          ..write('communityId: $communityId, ')
          ..write('mode: $mode, ')
          ..write('areaId: $areaId, ')
          ..write('areaLabel: $areaLabel, ')
          ..write('localCode: $localCode, ')
          ..write('memberCount: $memberCount, ')
          ..write('acknowledgedCurrentCycle: $acknowledgedCurrentCycle, ')
          ..write('version: $version')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    accountId,
    communityId,
    mode,
    areaId,
    areaLabel,
    localCode,
    memberCount,
    acknowledgedCurrentCycle,
    version,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ScopedHousehold &&
          other.id == this.id &&
          other.accountId == this.accountId &&
          other.communityId == this.communityId &&
          other.mode == this.mode &&
          other.areaId == this.areaId &&
          other.areaLabel == this.areaLabel &&
          other.localCode == this.localCode &&
          other.memberCount == this.memberCount &&
          other.acknowledgedCurrentCycle == this.acknowledgedCurrentCycle &&
          other.version == this.version);
}

class ScopedHouseholdsCompanion extends UpdateCompanion<ScopedHousehold> {
  final Value<String> id;
  final Value<String> accountId;
  final Value<String> communityId;
  final Value<String> mode;
  final Value<String> areaId;
  final Value<String> areaLabel;
  final Value<String> localCode;
  final Value<int> memberCount;
  final Value<bool> acknowledgedCurrentCycle;
  final Value<int> version;
  final Value<int> rowid;
  const ScopedHouseholdsCompanion({
    this.id = const Value.absent(),
    this.accountId = const Value.absent(),
    this.communityId = const Value.absent(),
    this.mode = const Value.absent(),
    this.areaId = const Value.absent(),
    this.areaLabel = const Value.absent(),
    this.localCode = const Value.absent(),
    this.memberCount = const Value.absent(),
    this.acknowledgedCurrentCycle = const Value.absent(),
    this.version = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ScopedHouseholdsCompanion.insert({
    required String id,
    required String accountId,
    required String communityId,
    required String mode,
    required String areaId,
    required String areaLabel,
    required String localCode,
    required int memberCount,
    this.acknowledgedCurrentCycle = const Value.absent(),
    required int version,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       accountId = Value(accountId),
       communityId = Value(communityId),
       mode = Value(mode),
       areaId = Value(areaId),
       areaLabel = Value(areaLabel),
       localCode = Value(localCode),
       memberCount = Value(memberCount),
       version = Value(version);
  static Insertable<ScopedHousehold> custom({
    Expression<String>? id,
    Expression<String>? accountId,
    Expression<String>? communityId,
    Expression<String>? mode,
    Expression<String>? areaId,
    Expression<String>? areaLabel,
    Expression<String>? localCode,
    Expression<int>? memberCount,
    Expression<bool>? acknowledgedCurrentCycle,
    Expression<int>? version,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (accountId != null) 'account_id': accountId,
      if (communityId != null) 'community_id': communityId,
      if (mode != null) 'mode': mode,
      if (areaId != null) 'area_id': areaId,
      if (areaLabel != null) 'area_label': areaLabel,
      if (localCode != null) 'local_code': localCode,
      if (memberCount != null) 'member_count': memberCount,
      if (acknowledgedCurrentCycle != null)
        'acknowledged_current_cycle': acknowledgedCurrentCycle,
      if (version != null) 'version': version,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ScopedHouseholdsCompanion copyWith({
    Value<String>? id,
    Value<String>? accountId,
    Value<String>? communityId,
    Value<String>? mode,
    Value<String>? areaId,
    Value<String>? areaLabel,
    Value<String>? localCode,
    Value<int>? memberCount,
    Value<bool>? acknowledgedCurrentCycle,
    Value<int>? version,
    Value<int>? rowid,
  }) {
    return ScopedHouseholdsCompanion(
      id: id ?? this.id,
      accountId: accountId ?? this.accountId,
      communityId: communityId ?? this.communityId,
      mode: mode ?? this.mode,
      areaId: areaId ?? this.areaId,
      areaLabel: areaLabel ?? this.areaLabel,
      localCode: localCode ?? this.localCode,
      memberCount: memberCount ?? this.memberCount,
      acknowledgedCurrentCycle:
          acknowledgedCurrentCycle ?? this.acknowledgedCurrentCycle,
      version: version ?? this.version,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (accountId.present) {
      map['account_id'] = Variable<String>(accountId.value);
    }
    if (communityId.present) {
      map['community_id'] = Variable<String>(communityId.value);
    }
    if (mode.present) {
      map['mode'] = Variable<String>(mode.value);
    }
    if (areaId.present) {
      map['area_id'] = Variable<String>(areaId.value);
    }
    if (areaLabel.present) {
      map['area_label'] = Variable<String>(areaLabel.value);
    }
    if (localCode.present) {
      map['local_code'] = Variable<String>(localCode.value);
    }
    if (memberCount.present) {
      map['member_count'] = Variable<int>(memberCount.value);
    }
    if (acknowledgedCurrentCycle.present) {
      map['acknowledged_current_cycle'] = Variable<bool>(
        acknowledgedCurrentCycle.value,
      );
    }
    if (version.present) {
      map['version'] = Variable<int>(version.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ScopedHouseholdsCompanion(')
          ..write('id: $id, ')
          ..write('accountId: $accountId, ')
          ..write('communityId: $communityId, ')
          ..write('mode: $mode, ')
          ..write('areaId: $areaId, ')
          ..write('areaLabel: $areaLabel, ')
          ..write('localCode: $localCode, ')
          ..write('memberCount: $memberCount, ')
          ..write('acknowledgedCurrentCycle: $acknowledgedCurrentCycle, ')
          ..write('version: $version, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ScopedResidentsTable extends ScopedResidents
    with TableInfo<$ScopedResidentsTable, ScopedResident> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ScopedResidentsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _accountIdMeta = const VerificationMeta(
    'accountId',
  );
  @override
  late final GeneratedColumn<String> accountId = GeneratedColumn<String>(
    'account_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _communityIdMeta = const VerificationMeta(
    'communityId',
  );
  @override
  late final GeneratedColumn<String> communityId = GeneratedColumn<String>(
    'community_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _modeMeta = const VerificationMeta('mode');
  @override
  late final GeneratedColumn<String> mode = GeneratedColumn<String>(
    'mode',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _householdIdMeta = const VerificationMeta(
    'householdId',
  );
  @override
  late final GeneratedColumn<String> householdId = GeneratedColumn<String>(
    'household_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _areaIdMeta = const VerificationMeta('areaId');
  @override
  late final GeneratedColumn<String> areaId = GeneratedColumn<String>(
    'area_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _areaLabelMeta = const VerificationMeta(
    'areaLabel',
  );
  @override
  late final GeneratedColumn<String> areaLabel = GeneratedColumn<String>(
    'area_label',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _displayNameMeta = const VerificationMeta(
    'displayName',
  );
  @override
  late final GeneratedColumn<String> displayName = GeneratedColumn<String>(
    'display_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _ageBandMeta = const VerificationMeta(
    'ageBand',
  );
  @override
  late final GeneratedColumn<String> ageBand = GeneratedColumn<String>(
    'age_band',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _priorityBandMeta = const VerificationMeta(
    'priorityBand',
  );
  @override
  late final GeneratedColumn<String> priorityBand = GeneratedColumn<String>(
    'priority_band',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _needCodesJsonMeta = const VerificationMeta(
    'needCodesJson',
  );
  @override
  late final GeneratedColumn<String> needCodesJson = GeneratedColumn<String>(
    'need_codes_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('[]'),
  );
  static const VerificationMeta _whereaboutsMeta = const VerificationMeta(
    'whereabouts',
  );
  @override
  late final GeneratedColumn<String> whereabouts = GeneratedColumn<String>(
    'whereabouts',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _verifiedSiteIdMeta = const VerificationMeta(
    'verifiedSiteId',
  );
  @override
  late final GeneratedColumn<String> verifiedSiteId = GeneratedColumn<String>(
    'verified_site_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _hasConflictMeta = const VerificationMeta(
    'hasConflict',
  );
  @override
  late final GeneratedColumn<bool> hasConflict = GeneratedColumn<bool>(
    'has_conflict',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("has_conflict" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _versionMeta = const VerificationMeta(
    'version',
  );
  @override
  late final GeneratedColumn<int> version = GeneratedColumn<int>(
    'version',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    accountId,
    communityId,
    mode,
    householdId,
    areaId,
    areaLabel,
    displayName,
    ageBand,
    priorityBand,
    needCodesJson,
    whereabouts,
    verifiedSiteId,
    hasConflict,
    version,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'scoped_residents';
  @override
  VerificationContext validateIntegrity(
    Insertable<ScopedResident> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('account_id')) {
      context.handle(
        _accountIdMeta,
        accountId.isAcceptableOrUnknown(data['account_id']!, _accountIdMeta),
      );
    } else if (isInserting) {
      context.missing(_accountIdMeta);
    }
    if (data.containsKey('community_id')) {
      context.handle(
        _communityIdMeta,
        communityId.isAcceptableOrUnknown(
          data['community_id']!,
          _communityIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_communityIdMeta);
    }
    if (data.containsKey('mode')) {
      context.handle(
        _modeMeta,
        mode.isAcceptableOrUnknown(data['mode']!, _modeMeta),
      );
    } else if (isInserting) {
      context.missing(_modeMeta);
    }
    if (data.containsKey('household_id')) {
      context.handle(
        _householdIdMeta,
        householdId.isAcceptableOrUnknown(
          data['household_id']!,
          _householdIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_householdIdMeta);
    }
    if (data.containsKey('area_id')) {
      context.handle(
        _areaIdMeta,
        areaId.isAcceptableOrUnknown(data['area_id']!, _areaIdMeta),
      );
    } else if (isInserting) {
      context.missing(_areaIdMeta);
    }
    if (data.containsKey('area_label')) {
      context.handle(
        _areaLabelMeta,
        areaLabel.isAcceptableOrUnknown(data['area_label']!, _areaLabelMeta),
      );
    } else if (isInserting) {
      context.missing(_areaLabelMeta);
    }
    if (data.containsKey('display_name')) {
      context.handle(
        _displayNameMeta,
        displayName.isAcceptableOrUnknown(
          data['display_name']!,
          _displayNameMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_displayNameMeta);
    }
    if (data.containsKey('age_band')) {
      context.handle(
        _ageBandMeta,
        ageBand.isAcceptableOrUnknown(data['age_band']!, _ageBandMeta),
      );
    }
    if (data.containsKey('priority_band')) {
      context.handle(
        _priorityBandMeta,
        priorityBand.isAcceptableOrUnknown(
          data['priority_band']!,
          _priorityBandMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_priorityBandMeta);
    }
    if (data.containsKey('need_codes_json')) {
      context.handle(
        _needCodesJsonMeta,
        needCodesJson.isAcceptableOrUnknown(
          data['need_codes_json']!,
          _needCodesJsonMeta,
        ),
      );
    }
    if (data.containsKey('whereabouts')) {
      context.handle(
        _whereaboutsMeta,
        whereabouts.isAcceptableOrUnknown(
          data['whereabouts']!,
          _whereaboutsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_whereaboutsMeta);
    }
    if (data.containsKey('verified_site_id')) {
      context.handle(
        _verifiedSiteIdMeta,
        verifiedSiteId.isAcceptableOrUnknown(
          data['verified_site_id']!,
          _verifiedSiteIdMeta,
        ),
      );
    }
    if (data.containsKey('has_conflict')) {
      context.handle(
        _hasConflictMeta,
        hasConflict.isAcceptableOrUnknown(
          data['has_conflict']!,
          _hasConflictMeta,
        ),
      );
    }
    if (data.containsKey('version')) {
      context.handle(
        _versionMeta,
        version.isAcceptableOrUnknown(data['version']!, _versionMeta),
      );
    } else if (isInserting) {
      context.missing(_versionMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {accountId, mode, id};
  @override
  ScopedResident map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ScopedResident(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      accountId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}account_id'],
      )!,
      communityId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}community_id'],
      )!,
      mode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mode'],
      )!,
      householdId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}household_id'],
      )!,
      areaId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}area_id'],
      )!,
      areaLabel: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}area_label'],
      )!,
      displayName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}display_name'],
      )!,
      ageBand: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}age_band'],
      ),
      priorityBand: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}priority_band'],
      )!,
      needCodesJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}need_codes_json'],
      )!,
      whereabouts: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}whereabouts'],
      )!,
      verifiedSiteId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}verified_site_id'],
      ),
      hasConflict: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}has_conflict'],
      )!,
      version: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}version'],
      )!,
    );
  }

  @override
  $ScopedResidentsTable createAlias(String alias) {
    return $ScopedResidentsTable(attachedDatabase, alias);
  }
}

class ScopedResident extends DataClass implements Insertable<ScopedResident> {
  final String id;
  final String accountId;
  final String communityId;
  final String mode;
  final String householdId;
  final String areaId;
  final String areaLabel;
  final String displayName;
  final String? ageBand;
  final String priorityBand;
  final String needCodesJson;
  final String whereabouts;
  final String? verifiedSiteId;
  final bool hasConflict;
  final int version;
  const ScopedResident({
    required this.id,
    required this.accountId,
    required this.communityId,
    required this.mode,
    required this.householdId,
    required this.areaId,
    required this.areaLabel,
    required this.displayName,
    this.ageBand,
    required this.priorityBand,
    required this.needCodesJson,
    required this.whereabouts,
    this.verifiedSiteId,
    required this.hasConflict,
    required this.version,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['account_id'] = Variable<String>(accountId);
    map['community_id'] = Variable<String>(communityId);
    map['mode'] = Variable<String>(mode);
    map['household_id'] = Variable<String>(householdId);
    map['area_id'] = Variable<String>(areaId);
    map['area_label'] = Variable<String>(areaLabel);
    map['display_name'] = Variable<String>(displayName);
    if (!nullToAbsent || ageBand != null) {
      map['age_band'] = Variable<String>(ageBand);
    }
    map['priority_band'] = Variable<String>(priorityBand);
    map['need_codes_json'] = Variable<String>(needCodesJson);
    map['whereabouts'] = Variable<String>(whereabouts);
    if (!nullToAbsent || verifiedSiteId != null) {
      map['verified_site_id'] = Variable<String>(verifiedSiteId);
    }
    map['has_conflict'] = Variable<bool>(hasConflict);
    map['version'] = Variable<int>(version);
    return map;
  }

  ScopedResidentsCompanion toCompanion(bool nullToAbsent) {
    return ScopedResidentsCompanion(
      id: Value(id),
      accountId: Value(accountId),
      communityId: Value(communityId),
      mode: Value(mode),
      householdId: Value(householdId),
      areaId: Value(areaId),
      areaLabel: Value(areaLabel),
      displayName: Value(displayName),
      ageBand: ageBand == null && nullToAbsent
          ? const Value.absent()
          : Value(ageBand),
      priorityBand: Value(priorityBand),
      needCodesJson: Value(needCodesJson),
      whereabouts: Value(whereabouts),
      verifiedSiteId: verifiedSiteId == null && nullToAbsent
          ? const Value.absent()
          : Value(verifiedSiteId),
      hasConflict: Value(hasConflict),
      version: Value(version),
    );
  }

  factory ScopedResident.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ScopedResident(
      id: serializer.fromJson<String>(json['id']),
      accountId: serializer.fromJson<String>(json['accountId']),
      communityId: serializer.fromJson<String>(json['communityId']),
      mode: serializer.fromJson<String>(json['mode']),
      householdId: serializer.fromJson<String>(json['householdId']),
      areaId: serializer.fromJson<String>(json['areaId']),
      areaLabel: serializer.fromJson<String>(json['areaLabel']),
      displayName: serializer.fromJson<String>(json['displayName']),
      ageBand: serializer.fromJson<String?>(json['ageBand']),
      priorityBand: serializer.fromJson<String>(json['priorityBand']),
      needCodesJson: serializer.fromJson<String>(json['needCodesJson']),
      whereabouts: serializer.fromJson<String>(json['whereabouts']),
      verifiedSiteId: serializer.fromJson<String?>(json['verifiedSiteId']),
      hasConflict: serializer.fromJson<bool>(json['hasConflict']),
      version: serializer.fromJson<int>(json['version']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'accountId': serializer.toJson<String>(accountId),
      'communityId': serializer.toJson<String>(communityId),
      'mode': serializer.toJson<String>(mode),
      'householdId': serializer.toJson<String>(householdId),
      'areaId': serializer.toJson<String>(areaId),
      'areaLabel': serializer.toJson<String>(areaLabel),
      'displayName': serializer.toJson<String>(displayName),
      'ageBand': serializer.toJson<String?>(ageBand),
      'priorityBand': serializer.toJson<String>(priorityBand),
      'needCodesJson': serializer.toJson<String>(needCodesJson),
      'whereabouts': serializer.toJson<String>(whereabouts),
      'verifiedSiteId': serializer.toJson<String?>(verifiedSiteId),
      'hasConflict': serializer.toJson<bool>(hasConflict),
      'version': serializer.toJson<int>(version),
    };
  }

  ScopedResident copyWith({
    String? id,
    String? accountId,
    String? communityId,
    String? mode,
    String? householdId,
    String? areaId,
    String? areaLabel,
    String? displayName,
    Value<String?> ageBand = const Value.absent(),
    String? priorityBand,
    String? needCodesJson,
    String? whereabouts,
    Value<String?> verifiedSiteId = const Value.absent(),
    bool? hasConflict,
    int? version,
  }) => ScopedResident(
    id: id ?? this.id,
    accountId: accountId ?? this.accountId,
    communityId: communityId ?? this.communityId,
    mode: mode ?? this.mode,
    householdId: householdId ?? this.householdId,
    areaId: areaId ?? this.areaId,
    areaLabel: areaLabel ?? this.areaLabel,
    displayName: displayName ?? this.displayName,
    ageBand: ageBand.present ? ageBand.value : this.ageBand,
    priorityBand: priorityBand ?? this.priorityBand,
    needCodesJson: needCodesJson ?? this.needCodesJson,
    whereabouts: whereabouts ?? this.whereabouts,
    verifiedSiteId: verifiedSiteId.present
        ? verifiedSiteId.value
        : this.verifiedSiteId,
    hasConflict: hasConflict ?? this.hasConflict,
    version: version ?? this.version,
  );
  ScopedResident copyWithCompanion(ScopedResidentsCompanion data) {
    return ScopedResident(
      id: data.id.present ? data.id.value : this.id,
      accountId: data.accountId.present ? data.accountId.value : this.accountId,
      communityId: data.communityId.present
          ? data.communityId.value
          : this.communityId,
      mode: data.mode.present ? data.mode.value : this.mode,
      householdId: data.householdId.present
          ? data.householdId.value
          : this.householdId,
      areaId: data.areaId.present ? data.areaId.value : this.areaId,
      areaLabel: data.areaLabel.present ? data.areaLabel.value : this.areaLabel,
      displayName: data.displayName.present
          ? data.displayName.value
          : this.displayName,
      ageBand: data.ageBand.present ? data.ageBand.value : this.ageBand,
      priorityBand: data.priorityBand.present
          ? data.priorityBand.value
          : this.priorityBand,
      needCodesJson: data.needCodesJson.present
          ? data.needCodesJson.value
          : this.needCodesJson,
      whereabouts: data.whereabouts.present
          ? data.whereabouts.value
          : this.whereabouts,
      verifiedSiteId: data.verifiedSiteId.present
          ? data.verifiedSiteId.value
          : this.verifiedSiteId,
      hasConflict: data.hasConflict.present
          ? data.hasConflict.value
          : this.hasConflict,
      version: data.version.present ? data.version.value : this.version,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ScopedResident(')
          ..write('id: $id, ')
          ..write('accountId: $accountId, ')
          ..write('communityId: $communityId, ')
          ..write('mode: $mode, ')
          ..write('householdId: $householdId, ')
          ..write('areaId: $areaId, ')
          ..write('areaLabel: $areaLabel, ')
          ..write('displayName: $displayName, ')
          ..write('ageBand: $ageBand, ')
          ..write('priorityBand: $priorityBand, ')
          ..write('needCodesJson: $needCodesJson, ')
          ..write('whereabouts: $whereabouts, ')
          ..write('verifiedSiteId: $verifiedSiteId, ')
          ..write('hasConflict: $hasConflict, ')
          ..write('version: $version')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    accountId,
    communityId,
    mode,
    householdId,
    areaId,
    areaLabel,
    displayName,
    ageBand,
    priorityBand,
    needCodesJson,
    whereabouts,
    verifiedSiteId,
    hasConflict,
    version,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ScopedResident &&
          other.id == this.id &&
          other.accountId == this.accountId &&
          other.communityId == this.communityId &&
          other.mode == this.mode &&
          other.householdId == this.householdId &&
          other.areaId == this.areaId &&
          other.areaLabel == this.areaLabel &&
          other.displayName == this.displayName &&
          other.ageBand == this.ageBand &&
          other.priorityBand == this.priorityBand &&
          other.needCodesJson == this.needCodesJson &&
          other.whereabouts == this.whereabouts &&
          other.verifiedSiteId == this.verifiedSiteId &&
          other.hasConflict == this.hasConflict &&
          other.version == this.version);
}

class ScopedResidentsCompanion extends UpdateCompanion<ScopedResident> {
  final Value<String> id;
  final Value<String> accountId;
  final Value<String> communityId;
  final Value<String> mode;
  final Value<String> householdId;
  final Value<String> areaId;
  final Value<String> areaLabel;
  final Value<String> displayName;
  final Value<String?> ageBand;
  final Value<String> priorityBand;
  final Value<String> needCodesJson;
  final Value<String> whereabouts;
  final Value<String?> verifiedSiteId;
  final Value<bool> hasConflict;
  final Value<int> version;
  final Value<int> rowid;
  const ScopedResidentsCompanion({
    this.id = const Value.absent(),
    this.accountId = const Value.absent(),
    this.communityId = const Value.absent(),
    this.mode = const Value.absent(),
    this.householdId = const Value.absent(),
    this.areaId = const Value.absent(),
    this.areaLabel = const Value.absent(),
    this.displayName = const Value.absent(),
    this.ageBand = const Value.absent(),
    this.priorityBand = const Value.absent(),
    this.needCodesJson = const Value.absent(),
    this.whereabouts = const Value.absent(),
    this.verifiedSiteId = const Value.absent(),
    this.hasConflict = const Value.absent(),
    this.version = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ScopedResidentsCompanion.insert({
    required String id,
    required String accountId,
    required String communityId,
    required String mode,
    required String householdId,
    required String areaId,
    required String areaLabel,
    required String displayName,
    this.ageBand = const Value.absent(),
    required String priorityBand,
    this.needCodesJson = const Value.absent(),
    required String whereabouts,
    this.verifiedSiteId = const Value.absent(),
    this.hasConflict = const Value.absent(),
    required int version,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       accountId = Value(accountId),
       communityId = Value(communityId),
       mode = Value(mode),
       householdId = Value(householdId),
       areaId = Value(areaId),
       areaLabel = Value(areaLabel),
       displayName = Value(displayName),
       priorityBand = Value(priorityBand),
       whereabouts = Value(whereabouts),
       version = Value(version);
  static Insertable<ScopedResident> custom({
    Expression<String>? id,
    Expression<String>? accountId,
    Expression<String>? communityId,
    Expression<String>? mode,
    Expression<String>? householdId,
    Expression<String>? areaId,
    Expression<String>? areaLabel,
    Expression<String>? displayName,
    Expression<String>? ageBand,
    Expression<String>? priorityBand,
    Expression<String>? needCodesJson,
    Expression<String>? whereabouts,
    Expression<String>? verifiedSiteId,
    Expression<bool>? hasConflict,
    Expression<int>? version,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (accountId != null) 'account_id': accountId,
      if (communityId != null) 'community_id': communityId,
      if (mode != null) 'mode': mode,
      if (householdId != null) 'household_id': householdId,
      if (areaId != null) 'area_id': areaId,
      if (areaLabel != null) 'area_label': areaLabel,
      if (displayName != null) 'display_name': displayName,
      if (ageBand != null) 'age_band': ageBand,
      if (priorityBand != null) 'priority_band': priorityBand,
      if (needCodesJson != null) 'need_codes_json': needCodesJson,
      if (whereabouts != null) 'whereabouts': whereabouts,
      if (verifiedSiteId != null) 'verified_site_id': verifiedSiteId,
      if (hasConflict != null) 'has_conflict': hasConflict,
      if (version != null) 'version': version,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ScopedResidentsCompanion copyWith({
    Value<String>? id,
    Value<String>? accountId,
    Value<String>? communityId,
    Value<String>? mode,
    Value<String>? householdId,
    Value<String>? areaId,
    Value<String>? areaLabel,
    Value<String>? displayName,
    Value<String?>? ageBand,
    Value<String>? priorityBand,
    Value<String>? needCodesJson,
    Value<String>? whereabouts,
    Value<String?>? verifiedSiteId,
    Value<bool>? hasConflict,
    Value<int>? version,
    Value<int>? rowid,
  }) {
    return ScopedResidentsCompanion(
      id: id ?? this.id,
      accountId: accountId ?? this.accountId,
      communityId: communityId ?? this.communityId,
      mode: mode ?? this.mode,
      householdId: householdId ?? this.householdId,
      areaId: areaId ?? this.areaId,
      areaLabel: areaLabel ?? this.areaLabel,
      displayName: displayName ?? this.displayName,
      ageBand: ageBand ?? this.ageBand,
      priorityBand: priorityBand ?? this.priorityBand,
      needCodesJson: needCodesJson ?? this.needCodesJson,
      whereabouts: whereabouts ?? this.whereabouts,
      verifiedSiteId: verifiedSiteId ?? this.verifiedSiteId,
      hasConflict: hasConflict ?? this.hasConflict,
      version: version ?? this.version,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (accountId.present) {
      map['account_id'] = Variable<String>(accountId.value);
    }
    if (communityId.present) {
      map['community_id'] = Variable<String>(communityId.value);
    }
    if (mode.present) {
      map['mode'] = Variable<String>(mode.value);
    }
    if (householdId.present) {
      map['household_id'] = Variable<String>(householdId.value);
    }
    if (areaId.present) {
      map['area_id'] = Variable<String>(areaId.value);
    }
    if (areaLabel.present) {
      map['area_label'] = Variable<String>(areaLabel.value);
    }
    if (displayName.present) {
      map['display_name'] = Variable<String>(displayName.value);
    }
    if (ageBand.present) {
      map['age_band'] = Variable<String>(ageBand.value);
    }
    if (priorityBand.present) {
      map['priority_band'] = Variable<String>(priorityBand.value);
    }
    if (needCodesJson.present) {
      map['need_codes_json'] = Variable<String>(needCodesJson.value);
    }
    if (whereabouts.present) {
      map['whereabouts'] = Variable<String>(whereabouts.value);
    }
    if (verifiedSiteId.present) {
      map['verified_site_id'] = Variable<String>(verifiedSiteId.value);
    }
    if (hasConflict.present) {
      map['has_conflict'] = Variable<bool>(hasConflict.value);
    }
    if (version.present) {
      map['version'] = Variable<int>(version.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ScopedResidentsCompanion(')
          ..write('id: $id, ')
          ..write('accountId: $accountId, ')
          ..write('communityId: $communityId, ')
          ..write('mode: $mode, ')
          ..write('householdId: $householdId, ')
          ..write('areaId: $areaId, ')
          ..write('areaLabel: $areaLabel, ')
          ..write('displayName: $displayName, ')
          ..write('ageBand: $ageBand, ')
          ..write('priorityBand: $priorityBand, ')
          ..write('needCodesJson: $needCodesJson, ')
          ..write('whereabouts: $whereabouts, ')
          ..write('verifiedSiteId: $verifiedSiteId, ')
          ..write('hasConflict: $hasConflict, ')
          ..write('version: $version, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ScopedTasksTable extends ScopedTasks
    with TableInfo<$ScopedTasksTable, ScopedTask> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ScopedTasksTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _accountIdMeta = const VerificationMeta(
    'accountId',
  );
  @override
  late final GeneratedColumn<String> accountId = GeneratedColumn<String>(
    'account_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _communityIdMeta = const VerificationMeta(
    'communityId',
  );
  @override
  late final GeneratedColumn<String> communityId = GeneratedColumn<String>(
    'community_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _modeMeta = const VerificationMeta('mode');
  @override
  late final GeneratedColumn<String> mode = GeneratedColumn<String>(
    'mode',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  @override
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
    'kind',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _subjectKindMeta = const VerificationMeta(
    'subjectKind',
  );
  @override
  late final GeneratedColumn<String> subjectKind = GeneratedColumn<String>(
    'subject_kind',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _subjectIdMeta = const VerificationMeta(
    'subjectId',
  );
  @override
  late final GeneratedColumn<String> subjectId = GeneratedColumn<String>(
    'subject_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _subjectLabelMeta = const VerificationMeta(
    'subjectLabel',
  );
  @override
  late final GeneratedColumn<String> subjectLabel = GeneratedColumn<String>(
    'subject_label',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _statusMeta = const VerificationMeta('status');
  @override
  late final GeneratedColumn<String> status = GeneratedColumn<String>(
    'status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _requestIdMeta = const VerificationMeta(
    'requestId',
  );
  @override
  late final GeneratedColumn<String> requestId = GeneratedColumn<String>(
    'request_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _versionMeta = const VerificationMeta(
    'version',
  );
  @override
  late final GeneratedColumn<int> version = GeneratedColumn<int>(
    'version',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    accountId,
    communityId,
    mode,
    kind,
    subjectKind,
    subjectId,
    subjectLabel,
    status,
    requestId,
    version,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'scoped_tasks';
  @override
  VerificationContext validateIntegrity(
    Insertable<ScopedTask> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('account_id')) {
      context.handle(
        _accountIdMeta,
        accountId.isAcceptableOrUnknown(data['account_id']!, _accountIdMeta),
      );
    } else if (isInserting) {
      context.missing(_accountIdMeta);
    }
    if (data.containsKey('community_id')) {
      context.handle(
        _communityIdMeta,
        communityId.isAcceptableOrUnknown(
          data['community_id']!,
          _communityIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_communityIdMeta);
    }
    if (data.containsKey('mode')) {
      context.handle(
        _modeMeta,
        mode.isAcceptableOrUnknown(data['mode']!, _modeMeta),
      );
    } else if (isInserting) {
      context.missing(_modeMeta);
    }
    if (data.containsKey('kind')) {
      context.handle(
        _kindMeta,
        kind.isAcceptableOrUnknown(data['kind']!, _kindMeta),
      );
    } else if (isInserting) {
      context.missing(_kindMeta);
    }
    if (data.containsKey('subject_kind')) {
      context.handle(
        _subjectKindMeta,
        subjectKind.isAcceptableOrUnknown(
          data['subject_kind']!,
          _subjectKindMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_subjectKindMeta);
    }
    if (data.containsKey('subject_id')) {
      context.handle(
        _subjectIdMeta,
        subjectId.isAcceptableOrUnknown(data['subject_id']!, _subjectIdMeta),
      );
    } else if (isInserting) {
      context.missing(_subjectIdMeta);
    }
    if (data.containsKey('subject_label')) {
      context.handle(
        _subjectLabelMeta,
        subjectLabel.isAcceptableOrUnknown(
          data['subject_label']!,
          _subjectLabelMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_subjectLabelMeta);
    }
    if (data.containsKey('status')) {
      context.handle(
        _statusMeta,
        status.isAcceptableOrUnknown(data['status']!, _statusMeta),
      );
    } else if (isInserting) {
      context.missing(_statusMeta);
    }
    if (data.containsKey('request_id')) {
      context.handle(
        _requestIdMeta,
        requestId.isAcceptableOrUnknown(data['request_id']!, _requestIdMeta),
      );
    }
    if (data.containsKey('version')) {
      context.handle(
        _versionMeta,
        version.isAcceptableOrUnknown(data['version']!, _versionMeta),
      );
    } else if (isInserting) {
      context.missing(_versionMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {accountId, mode, id};
  @override
  ScopedTask map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ScopedTask(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      accountId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}account_id'],
      )!,
      communityId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}community_id'],
      )!,
      mode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mode'],
      )!,
      kind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kind'],
      )!,
      subjectKind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}subject_kind'],
      )!,
      subjectId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}subject_id'],
      )!,
      subjectLabel: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}subject_label'],
      )!,
      status: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}status'],
      )!,
      requestId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}request_id'],
      ),
      version: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}version'],
      )!,
    );
  }

  @override
  $ScopedTasksTable createAlias(String alias) {
    return $ScopedTasksTable(attachedDatabase, alias);
  }
}

class ScopedTask extends DataClass implements Insertable<ScopedTask> {
  final String id;
  final String accountId;
  final String communityId;
  final String mode;
  final String kind;
  final String subjectKind;
  final String subjectId;
  final String subjectLabel;
  final String status;
  final String? requestId;
  final int version;
  const ScopedTask({
    required this.id,
    required this.accountId,
    required this.communityId,
    required this.mode,
    required this.kind,
    required this.subjectKind,
    required this.subjectId,
    required this.subjectLabel,
    required this.status,
    this.requestId,
    required this.version,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['account_id'] = Variable<String>(accountId);
    map['community_id'] = Variable<String>(communityId);
    map['mode'] = Variable<String>(mode);
    map['kind'] = Variable<String>(kind);
    map['subject_kind'] = Variable<String>(subjectKind);
    map['subject_id'] = Variable<String>(subjectId);
    map['subject_label'] = Variable<String>(subjectLabel);
    map['status'] = Variable<String>(status);
    if (!nullToAbsent || requestId != null) {
      map['request_id'] = Variable<String>(requestId);
    }
    map['version'] = Variable<int>(version);
    return map;
  }

  ScopedTasksCompanion toCompanion(bool nullToAbsent) {
    return ScopedTasksCompanion(
      id: Value(id),
      accountId: Value(accountId),
      communityId: Value(communityId),
      mode: Value(mode),
      kind: Value(kind),
      subjectKind: Value(subjectKind),
      subjectId: Value(subjectId),
      subjectLabel: Value(subjectLabel),
      status: Value(status),
      requestId: requestId == null && nullToAbsent
          ? const Value.absent()
          : Value(requestId),
      version: Value(version),
    );
  }

  factory ScopedTask.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ScopedTask(
      id: serializer.fromJson<String>(json['id']),
      accountId: serializer.fromJson<String>(json['accountId']),
      communityId: serializer.fromJson<String>(json['communityId']),
      mode: serializer.fromJson<String>(json['mode']),
      kind: serializer.fromJson<String>(json['kind']),
      subjectKind: serializer.fromJson<String>(json['subjectKind']),
      subjectId: serializer.fromJson<String>(json['subjectId']),
      subjectLabel: serializer.fromJson<String>(json['subjectLabel']),
      status: serializer.fromJson<String>(json['status']),
      requestId: serializer.fromJson<String?>(json['requestId']),
      version: serializer.fromJson<int>(json['version']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'accountId': serializer.toJson<String>(accountId),
      'communityId': serializer.toJson<String>(communityId),
      'mode': serializer.toJson<String>(mode),
      'kind': serializer.toJson<String>(kind),
      'subjectKind': serializer.toJson<String>(subjectKind),
      'subjectId': serializer.toJson<String>(subjectId),
      'subjectLabel': serializer.toJson<String>(subjectLabel),
      'status': serializer.toJson<String>(status),
      'requestId': serializer.toJson<String?>(requestId),
      'version': serializer.toJson<int>(version),
    };
  }

  ScopedTask copyWith({
    String? id,
    String? accountId,
    String? communityId,
    String? mode,
    String? kind,
    String? subjectKind,
    String? subjectId,
    String? subjectLabel,
    String? status,
    Value<String?> requestId = const Value.absent(),
    int? version,
  }) => ScopedTask(
    id: id ?? this.id,
    accountId: accountId ?? this.accountId,
    communityId: communityId ?? this.communityId,
    mode: mode ?? this.mode,
    kind: kind ?? this.kind,
    subjectKind: subjectKind ?? this.subjectKind,
    subjectId: subjectId ?? this.subjectId,
    subjectLabel: subjectLabel ?? this.subjectLabel,
    status: status ?? this.status,
    requestId: requestId.present ? requestId.value : this.requestId,
    version: version ?? this.version,
  );
  ScopedTask copyWithCompanion(ScopedTasksCompanion data) {
    return ScopedTask(
      id: data.id.present ? data.id.value : this.id,
      accountId: data.accountId.present ? data.accountId.value : this.accountId,
      communityId: data.communityId.present
          ? data.communityId.value
          : this.communityId,
      mode: data.mode.present ? data.mode.value : this.mode,
      kind: data.kind.present ? data.kind.value : this.kind,
      subjectKind: data.subjectKind.present
          ? data.subjectKind.value
          : this.subjectKind,
      subjectId: data.subjectId.present ? data.subjectId.value : this.subjectId,
      subjectLabel: data.subjectLabel.present
          ? data.subjectLabel.value
          : this.subjectLabel,
      status: data.status.present ? data.status.value : this.status,
      requestId: data.requestId.present ? data.requestId.value : this.requestId,
      version: data.version.present ? data.version.value : this.version,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ScopedTask(')
          ..write('id: $id, ')
          ..write('accountId: $accountId, ')
          ..write('communityId: $communityId, ')
          ..write('mode: $mode, ')
          ..write('kind: $kind, ')
          ..write('subjectKind: $subjectKind, ')
          ..write('subjectId: $subjectId, ')
          ..write('subjectLabel: $subjectLabel, ')
          ..write('status: $status, ')
          ..write('requestId: $requestId, ')
          ..write('version: $version')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    accountId,
    communityId,
    mode,
    kind,
    subjectKind,
    subjectId,
    subjectLabel,
    status,
    requestId,
    version,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ScopedTask &&
          other.id == this.id &&
          other.accountId == this.accountId &&
          other.communityId == this.communityId &&
          other.mode == this.mode &&
          other.kind == this.kind &&
          other.subjectKind == this.subjectKind &&
          other.subjectId == this.subjectId &&
          other.subjectLabel == this.subjectLabel &&
          other.status == this.status &&
          other.requestId == this.requestId &&
          other.version == this.version);
}

class ScopedTasksCompanion extends UpdateCompanion<ScopedTask> {
  final Value<String> id;
  final Value<String> accountId;
  final Value<String> communityId;
  final Value<String> mode;
  final Value<String> kind;
  final Value<String> subjectKind;
  final Value<String> subjectId;
  final Value<String> subjectLabel;
  final Value<String> status;
  final Value<String?> requestId;
  final Value<int> version;
  final Value<int> rowid;
  const ScopedTasksCompanion({
    this.id = const Value.absent(),
    this.accountId = const Value.absent(),
    this.communityId = const Value.absent(),
    this.mode = const Value.absent(),
    this.kind = const Value.absent(),
    this.subjectKind = const Value.absent(),
    this.subjectId = const Value.absent(),
    this.subjectLabel = const Value.absent(),
    this.status = const Value.absent(),
    this.requestId = const Value.absent(),
    this.version = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ScopedTasksCompanion.insert({
    required String id,
    required String accountId,
    required String communityId,
    required String mode,
    required String kind,
    required String subjectKind,
    required String subjectId,
    required String subjectLabel,
    required String status,
    this.requestId = const Value.absent(),
    required int version,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       accountId = Value(accountId),
       communityId = Value(communityId),
       mode = Value(mode),
       kind = Value(kind),
       subjectKind = Value(subjectKind),
       subjectId = Value(subjectId),
       subjectLabel = Value(subjectLabel),
       status = Value(status),
       version = Value(version);
  static Insertable<ScopedTask> custom({
    Expression<String>? id,
    Expression<String>? accountId,
    Expression<String>? communityId,
    Expression<String>? mode,
    Expression<String>? kind,
    Expression<String>? subjectKind,
    Expression<String>? subjectId,
    Expression<String>? subjectLabel,
    Expression<String>? status,
    Expression<String>? requestId,
    Expression<int>? version,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (accountId != null) 'account_id': accountId,
      if (communityId != null) 'community_id': communityId,
      if (mode != null) 'mode': mode,
      if (kind != null) 'kind': kind,
      if (subjectKind != null) 'subject_kind': subjectKind,
      if (subjectId != null) 'subject_id': subjectId,
      if (subjectLabel != null) 'subject_label': subjectLabel,
      if (status != null) 'status': status,
      if (requestId != null) 'request_id': requestId,
      if (version != null) 'version': version,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ScopedTasksCompanion copyWith({
    Value<String>? id,
    Value<String>? accountId,
    Value<String>? communityId,
    Value<String>? mode,
    Value<String>? kind,
    Value<String>? subjectKind,
    Value<String>? subjectId,
    Value<String>? subjectLabel,
    Value<String>? status,
    Value<String?>? requestId,
    Value<int>? version,
    Value<int>? rowid,
  }) {
    return ScopedTasksCompanion(
      id: id ?? this.id,
      accountId: accountId ?? this.accountId,
      communityId: communityId ?? this.communityId,
      mode: mode ?? this.mode,
      kind: kind ?? this.kind,
      subjectKind: subjectKind ?? this.subjectKind,
      subjectId: subjectId ?? this.subjectId,
      subjectLabel: subjectLabel ?? this.subjectLabel,
      status: status ?? this.status,
      requestId: requestId ?? this.requestId,
      version: version ?? this.version,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (accountId.present) {
      map['account_id'] = Variable<String>(accountId.value);
    }
    if (communityId.present) {
      map['community_id'] = Variable<String>(communityId.value);
    }
    if (mode.present) {
      map['mode'] = Variable<String>(mode.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (subjectKind.present) {
      map['subject_kind'] = Variable<String>(subjectKind.value);
    }
    if (subjectId.present) {
      map['subject_id'] = Variable<String>(subjectId.value);
    }
    if (subjectLabel.present) {
      map['subject_label'] = Variable<String>(subjectLabel.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (requestId.present) {
      map['request_id'] = Variable<String>(requestId.value);
    }
    if (version.present) {
      map['version'] = Variable<int>(version.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ScopedTasksCompanion(')
          ..write('id: $id, ')
          ..write('accountId: $accountId, ')
          ..write('communityId: $communityId, ')
          ..write('mode: $mode, ')
          ..write('kind: $kind, ')
          ..write('subjectKind: $subjectKind, ')
          ..write('subjectId: $subjectId, ')
          ..write('subjectLabel: $subjectLabel, ')
          ..write('status: $status, ')
          ..write('requestId: $requestId, ')
          ..write('version: $version, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ScopedHelpRequestsTable extends ScopedHelpRequests
    with TableInfo<$ScopedHelpRequestsTable, ScopedHelpRequest> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ScopedHelpRequestsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _accountIdMeta = const VerificationMeta(
    'accountId',
  );
  @override
  late final GeneratedColumn<String> accountId = GeneratedColumn<String>(
    'account_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _communityIdMeta = const VerificationMeta(
    'communityId',
  );
  @override
  late final GeneratedColumn<String> communityId = GeneratedColumn<String>(
    'community_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _modeMeta = const VerificationMeta('mode');
  @override
  late final GeneratedColumn<String> mode = GeneratedColumn<String>(
    'mode',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _subjectKindMeta = const VerificationMeta(
    'subjectKind',
  );
  @override
  late final GeneratedColumn<String> subjectKind = GeneratedColumn<String>(
    'subject_kind',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _subjectIdMeta = const VerificationMeta(
    'subjectId',
  );
  @override
  late final GeneratedColumn<String> subjectId = GeneratedColumn<String>(
    'subject_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _subjectLabelMeta = const VerificationMeta(
    'subjectLabel',
  );
  @override
  late final GeneratedColumn<String> subjectLabel = GeneratedColumn<String>(
    'subject_label',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _categoryMeta = const VerificationMeta(
    'category',
  );
  @override
  late final GeneratedColumn<String> category = GeneratedColumn<String>(
    'category',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _statusMeta = const VerificationMeta('status');
  @override
  late final GeneratedColumn<String> status = GeneratedColumn<String>(
    'status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _versionMeta = const VerificationMeta(
    'version',
  );
  @override
  late final GeneratedColumn<int> version = GeneratedColumn<int>(
    'version',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    accountId,
    communityId,
    mode,
    subjectKind,
    subjectId,
    subjectLabel,
    category,
    status,
    version,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'scoped_help_requests';
  @override
  VerificationContext validateIntegrity(
    Insertable<ScopedHelpRequest> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('account_id')) {
      context.handle(
        _accountIdMeta,
        accountId.isAcceptableOrUnknown(data['account_id']!, _accountIdMeta),
      );
    } else if (isInserting) {
      context.missing(_accountIdMeta);
    }
    if (data.containsKey('community_id')) {
      context.handle(
        _communityIdMeta,
        communityId.isAcceptableOrUnknown(
          data['community_id']!,
          _communityIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_communityIdMeta);
    }
    if (data.containsKey('mode')) {
      context.handle(
        _modeMeta,
        mode.isAcceptableOrUnknown(data['mode']!, _modeMeta),
      );
    } else if (isInserting) {
      context.missing(_modeMeta);
    }
    if (data.containsKey('subject_kind')) {
      context.handle(
        _subjectKindMeta,
        subjectKind.isAcceptableOrUnknown(
          data['subject_kind']!,
          _subjectKindMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_subjectKindMeta);
    }
    if (data.containsKey('subject_id')) {
      context.handle(
        _subjectIdMeta,
        subjectId.isAcceptableOrUnknown(data['subject_id']!, _subjectIdMeta),
      );
    } else if (isInserting) {
      context.missing(_subjectIdMeta);
    }
    if (data.containsKey('subject_label')) {
      context.handle(
        _subjectLabelMeta,
        subjectLabel.isAcceptableOrUnknown(
          data['subject_label']!,
          _subjectLabelMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_subjectLabelMeta);
    }
    if (data.containsKey('category')) {
      context.handle(
        _categoryMeta,
        category.isAcceptableOrUnknown(data['category']!, _categoryMeta),
      );
    } else if (isInserting) {
      context.missing(_categoryMeta);
    }
    if (data.containsKey('status')) {
      context.handle(
        _statusMeta,
        status.isAcceptableOrUnknown(data['status']!, _statusMeta),
      );
    } else if (isInserting) {
      context.missing(_statusMeta);
    }
    if (data.containsKey('version')) {
      context.handle(
        _versionMeta,
        version.isAcceptableOrUnknown(data['version']!, _versionMeta),
      );
    } else if (isInserting) {
      context.missing(_versionMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {accountId, mode, id};
  @override
  ScopedHelpRequest map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ScopedHelpRequest(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      accountId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}account_id'],
      )!,
      communityId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}community_id'],
      )!,
      mode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mode'],
      )!,
      subjectKind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}subject_kind'],
      )!,
      subjectId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}subject_id'],
      )!,
      subjectLabel: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}subject_label'],
      )!,
      category: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}category'],
      )!,
      status: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}status'],
      )!,
      version: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}version'],
      )!,
    );
  }

  @override
  $ScopedHelpRequestsTable createAlias(String alias) {
    return $ScopedHelpRequestsTable(attachedDatabase, alias);
  }
}

class ScopedHelpRequest extends DataClass
    implements Insertable<ScopedHelpRequest> {
  final String id;
  final String accountId;
  final String communityId;
  final String mode;
  final String subjectKind;
  final String subjectId;
  final String subjectLabel;
  final String category;
  final String status;
  final int version;
  const ScopedHelpRequest({
    required this.id,
    required this.accountId,
    required this.communityId,
    required this.mode,
    required this.subjectKind,
    required this.subjectId,
    required this.subjectLabel,
    required this.category,
    required this.status,
    required this.version,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['account_id'] = Variable<String>(accountId);
    map['community_id'] = Variable<String>(communityId);
    map['mode'] = Variable<String>(mode);
    map['subject_kind'] = Variable<String>(subjectKind);
    map['subject_id'] = Variable<String>(subjectId);
    map['subject_label'] = Variable<String>(subjectLabel);
    map['category'] = Variable<String>(category);
    map['status'] = Variable<String>(status);
    map['version'] = Variable<int>(version);
    return map;
  }

  ScopedHelpRequestsCompanion toCompanion(bool nullToAbsent) {
    return ScopedHelpRequestsCompanion(
      id: Value(id),
      accountId: Value(accountId),
      communityId: Value(communityId),
      mode: Value(mode),
      subjectKind: Value(subjectKind),
      subjectId: Value(subjectId),
      subjectLabel: Value(subjectLabel),
      category: Value(category),
      status: Value(status),
      version: Value(version),
    );
  }

  factory ScopedHelpRequest.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ScopedHelpRequest(
      id: serializer.fromJson<String>(json['id']),
      accountId: serializer.fromJson<String>(json['accountId']),
      communityId: serializer.fromJson<String>(json['communityId']),
      mode: serializer.fromJson<String>(json['mode']),
      subjectKind: serializer.fromJson<String>(json['subjectKind']),
      subjectId: serializer.fromJson<String>(json['subjectId']),
      subjectLabel: serializer.fromJson<String>(json['subjectLabel']),
      category: serializer.fromJson<String>(json['category']),
      status: serializer.fromJson<String>(json['status']),
      version: serializer.fromJson<int>(json['version']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'accountId': serializer.toJson<String>(accountId),
      'communityId': serializer.toJson<String>(communityId),
      'mode': serializer.toJson<String>(mode),
      'subjectKind': serializer.toJson<String>(subjectKind),
      'subjectId': serializer.toJson<String>(subjectId),
      'subjectLabel': serializer.toJson<String>(subjectLabel),
      'category': serializer.toJson<String>(category),
      'status': serializer.toJson<String>(status),
      'version': serializer.toJson<int>(version),
    };
  }

  ScopedHelpRequest copyWith({
    String? id,
    String? accountId,
    String? communityId,
    String? mode,
    String? subjectKind,
    String? subjectId,
    String? subjectLabel,
    String? category,
    String? status,
    int? version,
  }) => ScopedHelpRequest(
    id: id ?? this.id,
    accountId: accountId ?? this.accountId,
    communityId: communityId ?? this.communityId,
    mode: mode ?? this.mode,
    subjectKind: subjectKind ?? this.subjectKind,
    subjectId: subjectId ?? this.subjectId,
    subjectLabel: subjectLabel ?? this.subjectLabel,
    category: category ?? this.category,
    status: status ?? this.status,
    version: version ?? this.version,
  );
  ScopedHelpRequest copyWithCompanion(ScopedHelpRequestsCompanion data) {
    return ScopedHelpRequest(
      id: data.id.present ? data.id.value : this.id,
      accountId: data.accountId.present ? data.accountId.value : this.accountId,
      communityId: data.communityId.present
          ? data.communityId.value
          : this.communityId,
      mode: data.mode.present ? data.mode.value : this.mode,
      subjectKind: data.subjectKind.present
          ? data.subjectKind.value
          : this.subjectKind,
      subjectId: data.subjectId.present ? data.subjectId.value : this.subjectId,
      subjectLabel: data.subjectLabel.present
          ? data.subjectLabel.value
          : this.subjectLabel,
      category: data.category.present ? data.category.value : this.category,
      status: data.status.present ? data.status.value : this.status,
      version: data.version.present ? data.version.value : this.version,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ScopedHelpRequest(')
          ..write('id: $id, ')
          ..write('accountId: $accountId, ')
          ..write('communityId: $communityId, ')
          ..write('mode: $mode, ')
          ..write('subjectKind: $subjectKind, ')
          ..write('subjectId: $subjectId, ')
          ..write('subjectLabel: $subjectLabel, ')
          ..write('category: $category, ')
          ..write('status: $status, ')
          ..write('version: $version')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    accountId,
    communityId,
    mode,
    subjectKind,
    subjectId,
    subjectLabel,
    category,
    status,
    version,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ScopedHelpRequest &&
          other.id == this.id &&
          other.accountId == this.accountId &&
          other.communityId == this.communityId &&
          other.mode == this.mode &&
          other.subjectKind == this.subjectKind &&
          other.subjectId == this.subjectId &&
          other.subjectLabel == this.subjectLabel &&
          other.category == this.category &&
          other.status == this.status &&
          other.version == this.version);
}

class ScopedHelpRequestsCompanion extends UpdateCompanion<ScopedHelpRequest> {
  final Value<String> id;
  final Value<String> accountId;
  final Value<String> communityId;
  final Value<String> mode;
  final Value<String> subjectKind;
  final Value<String> subjectId;
  final Value<String> subjectLabel;
  final Value<String> category;
  final Value<String> status;
  final Value<int> version;
  final Value<int> rowid;
  const ScopedHelpRequestsCompanion({
    this.id = const Value.absent(),
    this.accountId = const Value.absent(),
    this.communityId = const Value.absent(),
    this.mode = const Value.absent(),
    this.subjectKind = const Value.absent(),
    this.subjectId = const Value.absent(),
    this.subjectLabel = const Value.absent(),
    this.category = const Value.absent(),
    this.status = const Value.absent(),
    this.version = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ScopedHelpRequestsCompanion.insert({
    required String id,
    required String accountId,
    required String communityId,
    required String mode,
    required String subjectKind,
    required String subjectId,
    required String subjectLabel,
    required String category,
    required String status,
    required int version,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       accountId = Value(accountId),
       communityId = Value(communityId),
       mode = Value(mode),
       subjectKind = Value(subjectKind),
       subjectId = Value(subjectId),
       subjectLabel = Value(subjectLabel),
       category = Value(category),
       status = Value(status),
       version = Value(version);
  static Insertable<ScopedHelpRequest> custom({
    Expression<String>? id,
    Expression<String>? accountId,
    Expression<String>? communityId,
    Expression<String>? mode,
    Expression<String>? subjectKind,
    Expression<String>? subjectId,
    Expression<String>? subjectLabel,
    Expression<String>? category,
    Expression<String>? status,
    Expression<int>? version,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (accountId != null) 'account_id': accountId,
      if (communityId != null) 'community_id': communityId,
      if (mode != null) 'mode': mode,
      if (subjectKind != null) 'subject_kind': subjectKind,
      if (subjectId != null) 'subject_id': subjectId,
      if (subjectLabel != null) 'subject_label': subjectLabel,
      if (category != null) 'category': category,
      if (status != null) 'status': status,
      if (version != null) 'version': version,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ScopedHelpRequestsCompanion copyWith({
    Value<String>? id,
    Value<String>? accountId,
    Value<String>? communityId,
    Value<String>? mode,
    Value<String>? subjectKind,
    Value<String>? subjectId,
    Value<String>? subjectLabel,
    Value<String>? category,
    Value<String>? status,
    Value<int>? version,
    Value<int>? rowid,
  }) {
    return ScopedHelpRequestsCompanion(
      id: id ?? this.id,
      accountId: accountId ?? this.accountId,
      communityId: communityId ?? this.communityId,
      mode: mode ?? this.mode,
      subjectKind: subjectKind ?? this.subjectKind,
      subjectId: subjectId ?? this.subjectId,
      subjectLabel: subjectLabel ?? this.subjectLabel,
      category: category ?? this.category,
      status: status ?? this.status,
      version: version ?? this.version,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (accountId.present) {
      map['account_id'] = Variable<String>(accountId.value);
    }
    if (communityId.present) {
      map['community_id'] = Variable<String>(communityId.value);
    }
    if (mode.present) {
      map['mode'] = Variable<String>(mode.value);
    }
    if (subjectKind.present) {
      map['subject_kind'] = Variable<String>(subjectKind.value);
    }
    if (subjectId.present) {
      map['subject_id'] = Variable<String>(subjectId.value);
    }
    if (subjectLabel.present) {
      map['subject_label'] = Variable<String>(subjectLabel.value);
    }
    if (category.present) {
      map['category'] = Variable<String>(category.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (version.present) {
      map['version'] = Variable<int>(version.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ScopedHelpRequestsCompanion(')
          ..write('id: $id, ')
          ..write('accountId: $accountId, ')
          ..write('communityId: $communityId, ')
          ..write('mode: $mode, ')
          ..write('subjectKind: $subjectKind, ')
          ..write('subjectId: $subjectId, ')
          ..write('subjectLabel: $subjectLabel, ')
          ..write('category: $category, ')
          ..write('status: $status, ')
          ..write('version: $version, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $OutboxEventsTable extends OutboxEvents
    with TableInfo<$OutboxEventsTable, OutboxEvent> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $OutboxEventsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _eventIdMeta = const VerificationMeta(
    'eventId',
  );
  @override
  late final GeneratedColumn<String> eventId = GeneratedColumn<String>(
    'event_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _accountIdMeta = const VerificationMeta(
    'accountId',
  );
  @override
  late final GeneratedColumn<String> accountId = GeneratedColumn<String>(
    'account_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _communityIdMeta = const VerificationMeta(
    'communityId',
  );
  @override
  late final GeneratedColumn<String> communityId = GeneratedColumn<String>(
    'community_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _modeMeta = const VerificationMeta('mode');
  @override
  late final GeneratedColumn<String> mode = GeneratedColumn<String>(
    'mode',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _typeMeta = const VerificationMeta('type');
  @override
  late final GeneratedColumn<String> type = GeneratedColumn<String>(
    'type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _subjectKindMeta = const VerificationMeta(
    'subjectKind',
  );
  @override
  late final GeneratedColumn<String> subjectKind = GeneratedColumn<String>(
    'subject_kind',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _subjectIdMeta = const VerificationMeta(
    'subjectId',
  );
  @override
  late final GeneratedColumn<String> subjectId = GeneratedColumn<String>(
    'subject_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _actorIdMeta = const VerificationMeta(
    'actorId',
  );
  @override
  late final GeneratedColumn<String> actorId = GeneratedColumn<String>(
    'actor_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deviceIdMeta = const VerificationMeta(
    'deviceId',
  );
  @override
  late final GeneratedColumn<String> deviceId = GeneratedColumn<String>(
    'device_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _keyIdMeta = const VerificationMeta('keyId');
  @override
  late final GeneratedColumn<String> keyId = GeneratedColumn<String>(
    'key_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _leaseIdMeta = const VerificationMeta(
    'leaseId',
  );
  @override
  late final GeneratedColumn<String> leaseId = GeneratedColumn<String>(
    'lease_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _originMeta = const VerificationMeta('origin');
  @override
  late final GeneratedColumn<String> origin = GeneratedColumn<String>(
    'origin',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _originDataModeMeta = const VerificationMeta(
    'originDataMode',
  );
  @override
  late final GeneratedColumn<String> originDataMode = GeneratedColumn<String>(
    'origin_data_mode',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _originScopeEpochMeta = const VerificationMeta(
    'originScopeEpoch',
  );
  @override
  late final GeneratedColumn<int> originScopeEpoch = GeneratedColumn<int>(
    'origin_scope_epoch',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _canonicalBodyBytesMeta =
      const VerificationMeta('canonicalBodyBytes');
  @override
  late final GeneratedColumn<Uint8List> canonicalBodyBytes =
      GeneratedColumn<Uint8List>(
        'canonical_body_bytes',
        aliasedName,
        false,
        type: DriftSqlType.blob,
        requiredDuringInsert: true,
      );
  static const VerificationMeta _signatureBytesMeta = const VerificationMeta(
    'signatureBytes',
  );
  @override
  late final GeneratedColumn<Uint8List> signatureBytes =
      GeneratedColumn<Uint8List>(
        'signature_bytes',
        aliasedName,
        false,
        type: DriftSqlType.blob,
        requiredDuringInsert: true,
      );
  static const VerificationMeta _bodySha256HexMeta = const VerificationMeta(
    'bodySha256Hex',
  );
  @override
  late final GeneratedColumn<String> bodySha256Hex = GeneratedColumn<String>(
    'body_sha256_hex',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _statusMeta = const VerificationMeta('status');
  @override
  late final GeneratedColumn<String> status = GeneratedColumn<String>(
    'status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _retryCountMeta = const VerificationMeta(
    'retryCount',
  );
  @override
  late final GeneratedColumn<int> retryCount = GeneratedColumn<int>(
    'retry_count',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _nextRetryAtUtcMeta = const VerificationMeta(
    'nextRetryAtUtc',
  );
  @override
  late final GeneratedColumn<DateTime> nextRetryAtUtc =
      GeneratedColumn<DateTime>(
        'next_retry_at_utc',
        aliasedName,
        true,
        type: DriftSqlType.dateTime,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _errorCodeMeta = const VerificationMeta(
    'errorCode',
  );
  @override
  late final GeneratedColumn<String> errorCode = GeneratedColumn<String>(
    'error_code',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _lastAttemptAtUtcMeta = const VerificationMeta(
    'lastAttemptAtUtc',
  );
  @override
  late final GeneratedColumn<DateTime> lastAttemptAtUtc =
      GeneratedColumn<DateTime>(
        'last_attempt_at_utc',
        aliasedName,
        true,
        type: DriftSqlType.dateTime,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _dependencyEventIdMeta = const VerificationMeta(
    'dependencyEventId',
  );
  @override
  late final GeneratedColumn<String> dependencyEventId =
      GeneratedColumn<String>(
        'dependency_event_id',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _localCreatedAtUtcMeta = const VerificationMeta(
    'localCreatedAtUtc',
  );
  @override
  late final GeneratedColumn<DateTime> localCreatedAtUtc =
      GeneratedColumn<DateTime>(
        'local_created_at_utc',
        aliasedName,
        false,
        type: DriftSqlType.dateTime,
        requiredDuringInsert: true,
      );
  @override
  List<GeneratedColumn> get $columns => [
    eventId,
    accountId,
    communityId,
    mode,
    type,
    subjectKind,
    subjectId,
    actorId,
    deviceId,
    keyId,
    leaseId,
    origin,
    originDataMode,
    originScopeEpoch,
    canonicalBodyBytes,
    signatureBytes,
    bodySha256Hex,
    status,
    retryCount,
    nextRetryAtUtc,
    errorCode,
    lastAttemptAtUtc,
    dependencyEventId,
    localCreatedAtUtc,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'outbox_events';
  @override
  VerificationContext validateIntegrity(
    Insertable<OutboxEvent> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('event_id')) {
      context.handle(
        _eventIdMeta,
        eventId.isAcceptableOrUnknown(data['event_id']!, _eventIdMeta),
      );
    } else if (isInserting) {
      context.missing(_eventIdMeta);
    }
    if (data.containsKey('account_id')) {
      context.handle(
        _accountIdMeta,
        accountId.isAcceptableOrUnknown(data['account_id']!, _accountIdMeta),
      );
    } else if (isInserting) {
      context.missing(_accountIdMeta);
    }
    if (data.containsKey('community_id')) {
      context.handle(
        _communityIdMeta,
        communityId.isAcceptableOrUnknown(
          data['community_id']!,
          _communityIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_communityIdMeta);
    }
    if (data.containsKey('mode')) {
      context.handle(
        _modeMeta,
        mode.isAcceptableOrUnknown(data['mode']!, _modeMeta),
      );
    } else if (isInserting) {
      context.missing(_modeMeta);
    }
    if (data.containsKey('type')) {
      context.handle(
        _typeMeta,
        type.isAcceptableOrUnknown(data['type']!, _typeMeta),
      );
    } else if (isInserting) {
      context.missing(_typeMeta);
    }
    if (data.containsKey('subject_kind')) {
      context.handle(
        _subjectKindMeta,
        subjectKind.isAcceptableOrUnknown(
          data['subject_kind']!,
          _subjectKindMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_subjectKindMeta);
    }
    if (data.containsKey('subject_id')) {
      context.handle(
        _subjectIdMeta,
        subjectId.isAcceptableOrUnknown(data['subject_id']!, _subjectIdMeta),
      );
    } else if (isInserting) {
      context.missing(_subjectIdMeta);
    }
    if (data.containsKey('actor_id')) {
      context.handle(
        _actorIdMeta,
        actorId.isAcceptableOrUnknown(data['actor_id']!, _actorIdMeta),
      );
    } else if (isInserting) {
      context.missing(_actorIdMeta);
    }
    if (data.containsKey('device_id')) {
      context.handle(
        _deviceIdMeta,
        deviceId.isAcceptableOrUnknown(data['device_id']!, _deviceIdMeta),
      );
    } else if (isInserting) {
      context.missing(_deviceIdMeta);
    }
    if (data.containsKey('key_id')) {
      context.handle(
        _keyIdMeta,
        keyId.isAcceptableOrUnknown(data['key_id']!, _keyIdMeta),
      );
    } else if (isInserting) {
      context.missing(_keyIdMeta);
    }
    if (data.containsKey('lease_id')) {
      context.handle(
        _leaseIdMeta,
        leaseId.isAcceptableOrUnknown(data['lease_id']!, _leaseIdMeta),
      );
    } else if (isInserting) {
      context.missing(_leaseIdMeta);
    }
    if (data.containsKey('origin')) {
      context.handle(
        _originMeta,
        origin.isAcceptableOrUnknown(data['origin']!, _originMeta),
      );
    } else if (isInserting) {
      context.missing(_originMeta);
    }
    if (data.containsKey('origin_data_mode')) {
      context.handle(
        _originDataModeMeta,
        originDataMode.isAcceptableOrUnknown(
          data['origin_data_mode']!,
          _originDataModeMeta,
        ),
      );
    }
    if (data.containsKey('origin_scope_epoch')) {
      context.handle(
        _originScopeEpochMeta,
        originScopeEpoch.isAcceptableOrUnknown(
          data['origin_scope_epoch']!,
          _originScopeEpochMeta,
        ),
      );
    }
    if (data.containsKey('canonical_body_bytes')) {
      context.handle(
        _canonicalBodyBytesMeta,
        canonicalBodyBytes.isAcceptableOrUnknown(
          data['canonical_body_bytes']!,
          _canonicalBodyBytesMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_canonicalBodyBytesMeta);
    }
    if (data.containsKey('signature_bytes')) {
      context.handle(
        _signatureBytesMeta,
        signatureBytes.isAcceptableOrUnknown(
          data['signature_bytes']!,
          _signatureBytesMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_signatureBytesMeta);
    }
    if (data.containsKey('body_sha256_hex')) {
      context.handle(
        _bodySha256HexMeta,
        bodySha256Hex.isAcceptableOrUnknown(
          data['body_sha256_hex']!,
          _bodySha256HexMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_bodySha256HexMeta);
    }
    if (data.containsKey('status')) {
      context.handle(
        _statusMeta,
        status.isAcceptableOrUnknown(data['status']!, _statusMeta),
      );
    } else if (isInserting) {
      context.missing(_statusMeta);
    }
    if (data.containsKey('retry_count')) {
      context.handle(
        _retryCountMeta,
        retryCount.isAcceptableOrUnknown(data['retry_count']!, _retryCountMeta),
      );
    }
    if (data.containsKey('next_retry_at_utc')) {
      context.handle(
        _nextRetryAtUtcMeta,
        nextRetryAtUtc.isAcceptableOrUnknown(
          data['next_retry_at_utc']!,
          _nextRetryAtUtcMeta,
        ),
      );
    }
    if (data.containsKey('error_code')) {
      context.handle(
        _errorCodeMeta,
        errorCode.isAcceptableOrUnknown(data['error_code']!, _errorCodeMeta),
      );
    }
    if (data.containsKey('last_attempt_at_utc')) {
      context.handle(
        _lastAttemptAtUtcMeta,
        lastAttemptAtUtc.isAcceptableOrUnknown(
          data['last_attempt_at_utc']!,
          _lastAttemptAtUtcMeta,
        ),
      );
    }
    if (data.containsKey('dependency_event_id')) {
      context.handle(
        _dependencyEventIdMeta,
        dependencyEventId.isAcceptableOrUnknown(
          data['dependency_event_id']!,
          _dependencyEventIdMeta,
        ),
      );
    }
    if (data.containsKey('local_created_at_utc')) {
      context.handle(
        _localCreatedAtUtcMeta,
        localCreatedAtUtc.isAcceptableOrUnknown(
          data['local_created_at_utc']!,
          _localCreatedAtUtcMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_localCreatedAtUtcMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {eventId};
  @override
  OutboxEvent map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return OutboxEvent(
      eventId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}event_id'],
      )!,
      accountId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}account_id'],
      )!,
      communityId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}community_id'],
      )!,
      mode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mode'],
      )!,
      type: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}type'],
      )!,
      subjectKind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}subject_kind'],
      )!,
      subjectId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}subject_id'],
      )!,
      actorId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}actor_id'],
      )!,
      deviceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}device_id'],
      )!,
      keyId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}key_id'],
      )!,
      leaseId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}lease_id'],
      )!,
      origin: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}origin'],
      )!,
      originDataMode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}origin_data_mode'],
      ),
      originScopeEpoch: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}origin_scope_epoch'],
      ),
      canonicalBodyBytes: attachedDatabase.typeMapping.read(
        DriftSqlType.blob,
        data['${effectivePrefix}canonical_body_bytes'],
      )!,
      signatureBytes: attachedDatabase.typeMapping.read(
        DriftSqlType.blob,
        data['${effectivePrefix}signature_bytes'],
      )!,
      bodySha256Hex: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}body_sha256_hex'],
      )!,
      status: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}status'],
      )!,
      retryCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}retry_count'],
      )!,
      nextRetryAtUtc: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}next_retry_at_utc'],
      ),
      errorCode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}error_code'],
      ),
      lastAttemptAtUtc: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}last_attempt_at_utc'],
      ),
      dependencyEventId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}dependency_event_id'],
      ),
      localCreatedAtUtc: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}local_created_at_utc'],
      )!,
    );
  }

  @override
  $OutboxEventsTable createAlias(String alias) {
    return $OutboxEventsTable(attachedDatabase, alias);
  }
}

class OutboxEvent extends DataClass implements Insertable<OutboxEvent> {
  final String eventId;
  final String accountId;
  final String communityId;
  final String mode;
  final String type;
  final String subjectKind;
  final String subjectId;
  final String actorId;
  final String deviceId;
  final String keyId;
  final String leaseId;
  final String origin;
  final String? originDataMode;
  final int? originScopeEpoch;
  final Uint8List canonicalBodyBytes;
  final Uint8List signatureBytes;
  final String bodySha256Hex;
  final String status;
  final int retryCount;
  final DateTime? nextRetryAtUtc;
  final String? errorCode;
  final DateTime? lastAttemptAtUtc;
  final String? dependencyEventId;
  final DateTime localCreatedAtUtc;
  const OutboxEvent({
    required this.eventId,
    required this.accountId,
    required this.communityId,
    required this.mode,
    required this.type,
    required this.subjectKind,
    required this.subjectId,
    required this.actorId,
    required this.deviceId,
    required this.keyId,
    required this.leaseId,
    required this.origin,
    this.originDataMode,
    this.originScopeEpoch,
    required this.canonicalBodyBytes,
    required this.signatureBytes,
    required this.bodySha256Hex,
    required this.status,
    required this.retryCount,
    this.nextRetryAtUtc,
    this.errorCode,
    this.lastAttemptAtUtc,
    this.dependencyEventId,
    required this.localCreatedAtUtc,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['event_id'] = Variable<String>(eventId);
    map['account_id'] = Variable<String>(accountId);
    map['community_id'] = Variable<String>(communityId);
    map['mode'] = Variable<String>(mode);
    map['type'] = Variable<String>(type);
    map['subject_kind'] = Variable<String>(subjectKind);
    map['subject_id'] = Variable<String>(subjectId);
    map['actor_id'] = Variable<String>(actorId);
    map['device_id'] = Variable<String>(deviceId);
    map['key_id'] = Variable<String>(keyId);
    map['lease_id'] = Variable<String>(leaseId);
    map['origin'] = Variable<String>(origin);
    if (!nullToAbsent || originDataMode != null) {
      map['origin_data_mode'] = Variable<String>(originDataMode);
    }
    if (!nullToAbsent || originScopeEpoch != null) {
      map['origin_scope_epoch'] = Variable<int>(originScopeEpoch);
    }
    map['canonical_body_bytes'] = Variable<Uint8List>(canonicalBodyBytes);
    map['signature_bytes'] = Variable<Uint8List>(signatureBytes);
    map['body_sha256_hex'] = Variable<String>(bodySha256Hex);
    map['status'] = Variable<String>(status);
    map['retry_count'] = Variable<int>(retryCount);
    if (!nullToAbsent || nextRetryAtUtc != null) {
      map['next_retry_at_utc'] = Variable<DateTime>(nextRetryAtUtc);
    }
    if (!nullToAbsent || errorCode != null) {
      map['error_code'] = Variable<String>(errorCode);
    }
    if (!nullToAbsent || lastAttemptAtUtc != null) {
      map['last_attempt_at_utc'] = Variable<DateTime>(lastAttemptAtUtc);
    }
    if (!nullToAbsent || dependencyEventId != null) {
      map['dependency_event_id'] = Variable<String>(dependencyEventId);
    }
    map['local_created_at_utc'] = Variable<DateTime>(localCreatedAtUtc);
    return map;
  }

  OutboxEventsCompanion toCompanion(bool nullToAbsent) {
    return OutboxEventsCompanion(
      eventId: Value(eventId),
      accountId: Value(accountId),
      communityId: Value(communityId),
      mode: Value(mode),
      type: Value(type),
      subjectKind: Value(subjectKind),
      subjectId: Value(subjectId),
      actorId: Value(actorId),
      deviceId: Value(deviceId),
      keyId: Value(keyId),
      leaseId: Value(leaseId),
      origin: Value(origin),
      originDataMode: originDataMode == null && nullToAbsent
          ? const Value.absent()
          : Value(originDataMode),
      originScopeEpoch: originScopeEpoch == null && nullToAbsent
          ? const Value.absent()
          : Value(originScopeEpoch),
      canonicalBodyBytes: Value(canonicalBodyBytes),
      signatureBytes: Value(signatureBytes),
      bodySha256Hex: Value(bodySha256Hex),
      status: Value(status),
      retryCount: Value(retryCount),
      nextRetryAtUtc: nextRetryAtUtc == null && nullToAbsent
          ? const Value.absent()
          : Value(nextRetryAtUtc),
      errorCode: errorCode == null && nullToAbsent
          ? const Value.absent()
          : Value(errorCode),
      lastAttemptAtUtc: lastAttemptAtUtc == null && nullToAbsent
          ? const Value.absent()
          : Value(lastAttemptAtUtc),
      dependencyEventId: dependencyEventId == null && nullToAbsent
          ? const Value.absent()
          : Value(dependencyEventId),
      localCreatedAtUtc: Value(localCreatedAtUtc),
    );
  }

  factory OutboxEvent.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return OutboxEvent(
      eventId: serializer.fromJson<String>(json['eventId']),
      accountId: serializer.fromJson<String>(json['accountId']),
      communityId: serializer.fromJson<String>(json['communityId']),
      mode: serializer.fromJson<String>(json['mode']),
      type: serializer.fromJson<String>(json['type']),
      subjectKind: serializer.fromJson<String>(json['subjectKind']),
      subjectId: serializer.fromJson<String>(json['subjectId']),
      actorId: serializer.fromJson<String>(json['actorId']),
      deviceId: serializer.fromJson<String>(json['deviceId']),
      keyId: serializer.fromJson<String>(json['keyId']),
      leaseId: serializer.fromJson<String>(json['leaseId']),
      origin: serializer.fromJson<String>(json['origin']),
      originDataMode: serializer.fromJson<String?>(json['originDataMode']),
      originScopeEpoch: serializer.fromJson<int?>(json['originScopeEpoch']),
      canonicalBodyBytes: serializer.fromJson<Uint8List>(
        json['canonicalBodyBytes'],
      ),
      signatureBytes: serializer.fromJson<Uint8List>(json['signatureBytes']),
      bodySha256Hex: serializer.fromJson<String>(json['bodySha256Hex']),
      status: serializer.fromJson<String>(json['status']),
      retryCount: serializer.fromJson<int>(json['retryCount']),
      nextRetryAtUtc: serializer.fromJson<DateTime?>(json['nextRetryAtUtc']),
      errorCode: serializer.fromJson<String?>(json['errorCode']),
      lastAttemptAtUtc: serializer.fromJson<DateTime?>(
        json['lastAttemptAtUtc'],
      ),
      dependencyEventId: serializer.fromJson<String?>(
        json['dependencyEventId'],
      ),
      localCreatedAtUtc: serializer.fromJson<DateTime>(
        json['localCreatedAtUtc'],
      ),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'eventId': serializer.toJson<String>(eventId),
      'accountId': serializer.toJson<String>(accountId),
      'communityId': serializer.toJson<String>(communityId),
      'mode': serializer.toJson<String>(mode),
      'type': serializer.toJson<String>(type),
      'subjectKind': serializer.toJson<String>(subjectKind),
      'subjectId': serializer.toJson<String>(subjectId),
      'actorId': serializer.toJson<String>(actorId),
      'deviceId': serializer.toJson<String>(deviceId),
      'keyId': serializer.toJson<String>(keyId),
      'leaseId': serializer.toJson<String>(leaseId),
      'origin': serializer.toJson<String>(origin),
      'originDataMode': serializer.toJson<String?>(originDataMode),
      'originScopeEpoch': serializer.toJson<int?>(originScopeEpoch),
      'canonicalBodyBytes': serializer.toJson<Uint8List>(canonicalBodyBytes),
      'signatureBytes': serializer.toJson<Uint8List>(signatureBytes),
      'bodySha256Hex': serializer.toJson<String>(bodySha256Hex),
      'status': serializer.toJson<String>(status),
      'retryCount': serializer.toJson<int>(retryCount),
      'nextRetryAtUtc': serializer.toJson<DateTime?>(nextRetryAtUtc),
      'errorCode': serializer.toJson<String?>(errorCode),
      'lastAttemptAtUtc': serializer.toJson<DateTime?>(lastAttemptAtUtc),
      'dependencyEventId': serializer.toJson<String?>(dependencyEventId),
      'localCreatedAtUtc': serializer.toJson<DateTime>(localCreatedAtUtc),
    };
  }

  OutboxEvent copyWith({
    String? eventId,
    String? accountId,
    String? communityId,
    String? mode,
    String? type,
    String? subjectKind,
    String? subjectId,
    String? actorId,
    String? deviceId,
    String? keyId,
    String? leaseId,
    String? origin,
    Value<String?> originDataMode = const Value.absent(),
    Value<int?> originScopeEpoch = const Value.absent(),
    Uint8List? canonicalBodyBytes,
    Uint8List? signatureBytes,
    String? bodySha256Hex,
    String? status,
    int? retryCount,
    Value<DateTime?> nextRetryAtUtc = const Value.absent(),
    Value<String?> errorCode = const Value.absent(),
    Value<DateTime?> lastAttemptAtUtc = const Value.absent(),
    Value<String?> dependencyEventId = const Value.absent(),
    DateTime? localCreatedAtUtc,
  }) => OutboxEvent(
    eventId: eventId ?? this.eventId,
    accountId: accountId ?? this.accountId,
    communityId: communityId ?? this.communityId,
    mode: mode ?? this.mode,
    type: type ?? this.type,
    subjectKind: subjectKind ?? this.subjectKind,
    subjectId: subjectId ?? this.subjectId,
    actorId: actorId ?? this.actorId,
    deviceId: deviceId ?? this.deviceId,
    keyId: keyId ?? this.keyId,
    leaseId: leaseId ?? this.leaseId,
    origin: origin ?? this.origin,
    originDataMode: originDataMode.present
        ? originDataMode.value
        : this.originDataMode,
    originScopeEpoch: originScopeEpoch.present
        ? originScopeEpoch.value
        : this.originScopeEpoch,
    canonicalBodyBytes: canonicalBodyBytes ?? this.canonicalBodyBytes,
    signatureBytes: signatureBytes ?? this.signatureBytes,
    bodySha256Hex: bodySha256Hex ?? this.bodySha256Hex,
    status: status ?? this.status,
    retryCount: retryCount ?? this.retryCount,
    nextRetryAtUtc: nextRetryAtUtc.present
        ? nextRetryAtUtc.value
        : this.nextRetryAtUtc,
    errorCode: errorCode.present ? errorCode.value : this.errorCode,
    lastAttemptAtUtc: lastAttemptAtUtc.present
        ? lastAttemptAtUtc.value
        : this.lastAttemptAtUtc,
    dependencyEventId: dependencyEventId.present
        ? dependencyEventId.value
        : this.dependencyEventId,
    localCreatedAtUtc: localCreatedAtUtc ?? this.localCreatedAtUtc,
  );
  OutboxEvent copyWithCompanion(OutboxEventsCompanion data) {
    return OutboxEvent(
      eventId: data.eventId.present ? data.eventId.value : this.eventId,
      accountId: data.accountId.present ? data.accountId.value : this.accountId,
      communityId: data.communityId.present
          ? data.communityId.value
          : this.communityId,
      mode: data.mode.present ? data.mode.value : this.mode,
      type: data.type.present ? data.type.value : this.type,
      subjectKind: data.subjectKind.present
          ? data.subjectKind.value
          : this.subjectKind,
      subjectId: data.subjectId.present ? data.subjectId.value : this.subjectId,
      actorId: data.actorId.present ? data.actorId.value : this.actorId,
      deviceId: data.deviceId.present ? data.deviceId.value : this.deviceId,
      keyId: data.keyId.present ? data.keyId.value : this.keyId,
      leaseId: data.leaseId.present ? data.leaseId.value : this.leaseId,
      origin: data.origin.present ? data.origin.value : this.origin,
      originDataMode: data.originDataMode.present
          ? data.originDataMode.value
          : this.originDataMode,
      originScopeEpoch: data.originScopeEpoch.present
          ? data.originScopeEpoch.value
          : this.originScopeEpoch,
      canonicalBodyBytes: data.canonicalBodyBytes.present
          ? data.canonicalBodyBytes.value
          : this.canonicalBodyBytes,
      signatureBytes: data.signatureBytes.present
          ? data.signatureBytes.value
          : this.signatureBytes,
      bodySha256Hex: data.bodySha256Hex.present
          ? data.bodySha256Hex.value
          : this.bodySha256Hex,
      status: data.status.present ? data.status.value : this.status,
      retryCount: data.retryCount.present
          ? data.retryCount.value
          : this.retryCount,
      nextRetryAtUtc: data.nextRetryAtUtc.present
          ? data.nextRetryAtUtc.value
          : this.nextRetryAtUtc,
      errorCode: data.errorCode.present ? data.errorCode.value : this.errorCode,
      lastAttemptAtUtc: data.lastAttemptAtUtc.present
          ? data.lastAttemptAtUtc.value
          : this.lastAttemptAtUtc,
      dependencyEventId: data.dependencyEventId.present
          ? data.dependencyEventId.value
          : this.dependencyEventId,
      localCreatedAtUtc: data.localCreatedAtUtc.present
          ? data.localCreatedAtUtc.value
          : this.localCreatedAtUtc,
    );
  }

  @override
  String toString() {
    return (StringBuffer('OutboxEvent(')
          ..write('eventId: $eventId, ')
          ..write('accountId: $accountId, ')
          ..write('communityId: $communityId, ')
          ..write('mode: $mode, ')
          ..write('type: $type, ')
          ..write('subjectKind: $subjectKind, ')
          ..write('subjectId: $subjectId, ')
          ..write('actorId: $actorId, ')
          ..write('deviceId: $deviceId, ')
          ..write('keyId: $keyId, ')
          ..write('leaseId: $leaseId, ')
          ..write('origin: $origin, ')
          ..write('originDataMode: $originDataMode, ')
          ..write('originScopeEpoch: $originScopeEpoch, ')
          ..write('canonicalBodyBytes: $canonicalBodyBytes, ')
          ..write('signatureBytes: $signatureBytes, ')
          ..write('bodySha256Hex: $bodySha256Hex, ')
          ..write('status: $status, ')
          ..write('retryCount: $retryCount, ')
          ..write('nextRetryAtUtc: $nextRetryAtUtc, ')
          ..write('errorCode: $errorCode, ')
          ..write('lastAttemptAtUtc: $lastAttemptAtUtc, ')
          ..write('dependencyEventId: $dependencyEventId, ')
          ..write('localCreatedAtUtc: $localCreatedAtUtc')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hashAll([
    eventId,
    accountId,
    communityId,
    mode,
    type,
    subjectKind,
    subjectId,
    actorId,
    deviceId,
    keyId,
    leaseId,
    origin,
    originDataMode,
    originScopeEpoch,
    $driftBlobEquality.hash(canonicalBodyBytes),
    $driftBlobEquality.hash(signatureBytes),
    bodySha256Hex,
    status,
    retryCount,
    nextRetryAtUtc,
    errorCode,
    lastAttemptAtUtc,
    dependencyEventId,
    localCreatedAtUtc,
  ]);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is OutboxEvent &&
          other.eventId == this.eventId &&
          other.accountId == this.accountId &&
          other.communityId == this.communityId &&
          other.mode == this.mode &&
          other.type == this.type &&
          other.subjectKind == this.subjectKind &&
          other.subjectId == this.subjectId &&
          other.actorId == this.actorId &&
          other.deviceId == this.deviceId &&
          other.keyId == this.keyId &&
          other.leaseId == this.leaseId &&
          other.origin == this.origin &&
          other.originDataMode == this.originDataMode &&
          other.originScopeEpoch == this.originScopeEpoch &&
          $driftBlobEquality.equals(
            other.canonicalBodyBytes,
            this.canonicalBodyBytes,
          ) &&
          $driftBlobEquality.equals(
            other.signatureBytes,
            this.signatureBytes,
          ) &&
          other.bodySha256Hex == this.bodySha256Hex &&
          other.status == this.status &&
          other.retryCount == this.retryCount &&
          other.nextRetryAtUtc == this.nextRetryAtUtc &&
          other.errorCode == this.errorCode &&
          other.lastAttemptAtUtc == this.lastAttemptAtUtc &&
          other.dependencyEventId == this.dependencyEventId &&
          other.localCreatedAtUtc == this.localCreatedAtUtc);
}

class OutboxEventsCompanion extends UpdateCompanion<OutboxEvent> {
  final Value<String> eventId;
  final Value<String> accountId;
  final Value<String> communityId;
  final Value<String> mode;
  final Value<String> type;
  final Value<String> subjectKind;
  final Value<String> subjectId;
  final Value<String> actorId;
  final Value<String> deviceId;
  final Value<String> keyId;
  final Value<String> leaseId;
  final Value<String> origin;
  final Value<String?> originDataMode;
  final Value<int?> originScopeEpoch;
  final Value<Uint8List> canonicalBodyBytes;
  final Value<Uint8List> signatureBytes;
  final Value<String> bodySha256Hex;
  final Value<String> status;
  final Value<int> retryCount;
  final Value<DateTime?> nextRetryAtUtc;
  final Value<String?> errorCode;
  final Value<DateTime?> lastAttemptAtUtc;
  final Value<String?> dependencyEventId;
  final Value<DateTime> localCreatedAtUtc;
  final Value<int> rowid;
  const OutboxEventsCompanion({
    this.eventId = const Value.absent(),
    this.accountId = const Value.absent(),
    this.communityId = const Value.absent(),
    this.mode = const Value.absent(),
    this.type = const Value.absent(),
    this.subjectKind = const Value.absent(),
    this.subjectId = const Value.absent(),
    this.actorId = const Value.absent(),
    this.deviceId = const Value.absent(),
    this.keyId = const Value.absent(),
    this.leaseId = const Value.absent(),
    this.origin = const Value.absent(),
    this.originDataMode = const Value.absent(),
    this.originScopeEpoch = const Value.absent(),
    this.canonicalBodyBytes = const Value.absent(),
    this.signatureBytes = const Value.absent(),
    this.bodySha256Hex = const Value.absent(),
    this.status = const Value.absent(),
    this.retryCount = const Value.absent(),
    this.nextRetryAtUtc = const Value.absent(),
    this.errorCode = const Value.absent(),
    this.lastAttemptAtUtc = const Value.absent(),
    this.dependencyEventId = const Value.absent(),
    this.localCreatedAtUtc = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  OutboxEventsCompanion.insert({
    required String eventId,
    required String accountId,
    required String communityId,
    required String mode,
    required String type,
    required String subjectKind,
    required String subjectId,
    required String actorId,
    required String deviceId,
    required String keyId,
    required String leaseId,
    required String origin,
    this.originDataMode = const Value.absent(),
    this.originScopeEpoch = const Value.absent(),
    required Uint8List canonicalBodyBytes,
    required Uint8List signatureBytes,
    required String bodySha256Hex,
    required String status,
    this.retryCount = const Value.absent(),
    this.nextRetryAtUtc = const Value.absent(),
    this.errorCode = const Value.absent(),
    this.lastAttemptAtUtc = const Value.absent(),
    this.dependencyEventId = const Value.absent(),
    required DateTime localCreatedAtUtc,
    this.rowid = const Value.absent(),
  }) : eventId = Value(eventId),
       accountId = Value(accountId),
       communityId = Value(communityId),
       mode = Value(mode),
       type = Value(type),
       subjectKind = Value(subjectKind),
       subjectId = Value(subjectId),
       actorId = Value(actorId),
       deviceId = Value(deviceId),
       keyId = Value(keyId),
       leaseId = Value(leaseId),
       origin = Value(origin),
       canonicalBodyBytes = Value(canonicalBodyBytes),
       signatureBytes = Value(signatureBytes),
       bodySha256Hex = Value(bodySha256Hex),
       status = Value(status),
       localCreatedAtUtc = Value(localCreatedAtUtc);
  static Insertable<OutboxEvent> custom({
    Expression<String>? eventId,
    Expression<String>? accountId,
    Expression<String>? communityId,
    Expression<String>? mode,
    Expression<String>? type,
    Expression<String>? subjectKind,
    Expression<String>? subjectId,
    Expression<String>? actorId,
    Expression<String>? deviceId,
    Expression<String>? keyId,
    Expression<String>? leaseId,
    Expression<String>? origin,
    Expression<String>? originDataMode,
    Expression<int>? originScopeEpoch,
    Expression<Uint8List>? canonicalBodyBytes,
    Expression<Uint8List>? signatureBytes,
    Expression<String>? bodySha256Hex,
    Expression<String>? status,
    Expression<int>? retryCount,
    Expression<DateTime>? nextRetryAtUtc,
    Expression<String>? errorCode,
    Expression<DateTime>? lastAttemptAtUtc,
    Expression<String>? dependencyEventId,
    Expression<DateTime>? localCreatedAtUtc,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (eventId != null) 'event_id': eventId,
      if (accountId != null) 'account_id': accountId,
      if (communityId != null) 'community_id': communityId,
      if (mode != null) 'mode': mode,
      if (type != null) 'type': type,
      if (subjectKind != null) 'subject_kind': subjectKind,
      if (subjectId != null) 'subject_id': subjectId,
      if (actorId != null) 'actor_id': actorId,
      if (deviceId != null) 'device_id': deviceId,
      if (keyId != null) 'key_id': keyId,
      if (leaseId != null) 'lease_id': leaseId,
      if (origin != null) 'origin': origin,
      if (originDataMode != null) 'origin_data_mode': originDataMode,
      if (originScopeEpoch != null) 'origin_scope_epoch': originScopeEpoch,
      if (canonicalBodyBytes != null)
        'canonical_body_bytes': canonicalBodyBytes,
      if (signatureBytes != null) 'signature_bytes': signatureBytes,
      if (bodySha256Hex != null) 'body_sha256_hex': bodySha256Hex,
      if (status != null) 'status': status,
      if (retryCount != null) 'retry_count': retryCount,
      if (nextRetryAtUtc != null) 'next_retry_at_utc': nextRetryAtUtc,
      if (errorCode != null) 'error_code': errorCode,
      if (lastAttemptAtUtc != null) 'last_attempt_at_utc': lastAttemptAtUtc,
      if (dependencyEventId != null) 'dependency_event_id': dependencyEventId,
      if (localCreatedAtUtc != null) 'local_created_at_utc': localCreatedAtUtc,
      if (rowid != null) 'rowid': rowid,
    });
  }

  OutboxEventsCompanion copyWith({
    Value<String>? eventId,
    Value<String>? accountId,
    Value<String>? communityId,
    Value<String>? mode,
    Value<String>? type,
    Value<String>? subjectKind,
    Value<String>? subjectId,
    Value<String>? actorId,
    Value<String>? deviceId,
    Value<String>? keyId,
    Value<String>? leaseId,
    Value<String>? origin,
    Value<String?>? originDataMode,
    Value<int?>? originScopeEpoch,
    Value<Uint8List>? canonicalBodyBytes,
    Value<Uint8List>? signatureBytes,
    Value<String>? bodySha256Hex,
    Value<String>? status,
    Value<int>? retryCount,
    Value<DateTime?>? nextRetryAtUtc,
    Value<String?>? errorCode,
    Value<DateTime?>? lastAttemptAtUtc,
    Value<String?>? dependencyEventId,
    Value<DateTime>? localCreatedAtUtc,
    Value<int>? rowid,
  }) {
    return OutboxEventsCompanion(
      eventId: eventId ?? this.eventId,
      accountId: accountId ?? this.accountId,
      communityId: communityId ?? this.communityId,
      mode: mode ?? this.mode,
      type: type ?? this.type,
      subjectKind: subjectKind ?? this.subjectKind,
      subjectId: subjectId ?? this.subjectId,
      actorId: actorId ?? this.actorId,
      deviceId: deviceId ?? this.deviceId,
      keyId: keyId ?? this.keyId,
      leaseId: leaseId ?? this.leaseId,
      origin: origin ?? this.origin,
      originDataMode: originDataMode ?? this.originDataMode,
      originScopeEpoch: originScopeEpoch ?? this.originScopeEpoch,
      canonicalBodyBytes: canonicalBodyBytes ?? this.canonicalBodyBytes,
      signatureBytes: signatureBytes ?? this.signatureBytes,
      bodySha256Hex: bodySha256Hex ?? this.bodySha256Hex,
      status: status ?? this.status,
      retryCount: retryCount ?? this.retryCount,
      nextRetryAtUtc: nextRetryAtUtc ?? this.nextRetryAtUtc,
      errorCode: errorCode ?? this.errorCode,
      lastAttemptAtUtc: lastAttemptAtUtc ?? this.lastAttemptAtUtc,
      dependencyEventId: dependencyEventId ?? this.dependencyEventId,
      localCreatedAtUtc: localCreatedAtUtc ?? this.localCreatedAtUtc,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (eventId.present) {
      map['event_id'] = Variable<String>(eventId.value);
    }
    if (accountId.present) {
      map['account_id'] = Variable<String>(accountId.value);
    }
    if (communityId.present) {
      map['community_id'] = Variable<String>(communityId.value);
    }
    if (mode.present) {
      map['mode'] = Variable<String>(mode.value);
    }
    if (type.present) {
      map['type'] = Variable<String>(type.value);
    }
    if (subjectKind.present) {
      map['subject_kind'] = Variable<String>(subjectKind.value);
    }
    if (subjectId.present) {
      map['subject_id'] = Variable<String>(subjectId.value);
    }
    if (actorId.present) {
      map['actor_id'] = Variable<String>(actorId.value);
    }
    if (deviceId.present) {
      map['device_id'] = Variable<String>(deviceId.value);
    }
    if (keyId.present) {
      map['key_id'] = Variable<String>(keyId.value);
    }
    if (leaseId.present) {
      map['lease_id'] = Variable<String>(leaseId.value);
    }
    if (origin.present) {
      map['origin'] = Variable<String>(origin.value);
    }
    if (originDataMode.present) {
      map['origin_data_mode'] = Variable<String>(originDataMode.value);
    }
    if (originScopeEpoch.present) {
      map['origin_scope_epoch'] = Variable<int>(originScopeEpoch.value);
    }
    if (canonicalBodyBytes.present) {
      map['canonical_body_bytes'] = Variable<Uint8List>(
        canonicalBodyBytes.value,
      );
    }
    if (signatureBytes.present) {
      map['signature_bytes'] = Variable<Uint8List>(signatureBytes.value);
    }
    if (bodySha256Hex.present) {
      map['body_sha256_hex'] = Variable<String>(bodySha256Hex.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (retryCount.present) {
      map['retry_count'] = Variable<int>(retryCount.value);
    }
    if (nextRetryAtUtc.present) {
      map['next_retry_at_utc'] = Variable<DateTime>(nextRetryAtUtc.value);
    }
    if (errorCode.present) {
      map['error_code'] = Variable<String>(errorCode.value);
    }
    if (lastAttemptAtUtc.present) {
      map['last_attempt_at_utc'] = Variable<DateTime>(lastAttemptAtUtc.value);
    }
    if (dependencyEventId.present) {
      map['dependency_event_id'] = Variable<String>(dependencyEventId.value);
    }
    if (localCreatedAtUtc.present) {
      map['local_created_at_utc'] = Variable<DateTime>(localCreatedAtUtc.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('OutboxEventsCompanion(')
          ..write('eventId: $eventId, ')
          ..write('accountId: $accountId, ')
          ..write('communityId: $communityId, ')
          ..write('mode: $mode, ')
          ..write('type: $type, ')
          ..write('subjectKind: $subjectKind, ')
          ..write('subjectId: $subjectId, ')
          ..write('actorId: $actorId, ')
          ..write('deviceId: $deviceId, ')
          ..write('keyId: $keyId, ')
          ..write('leaseId: $leaseId, ')
          ..write('origin: $origin, ')
          ..write('originDataMode: $originDataMode, ')
          ..write('originScopeEpoch: $originScopeEpoch, ')
          ..write('canonicalBodyBytes: $canonicalBodyBytes, ')
          ..write('signatureBytes: $signatureBytes, ')
          ..write('bodySha256Hex: $bodySha256Hex, ')
          ..write('status: $status, ')
          ..write('retryCount: $retryCount, ')
          ..write('nextRetryAtUtc: $nextRetryAtUtc, ')
          ..write('errorCode: $errorCode, ')
          ..write('lastAttemptAtUtc: $lastAttemptAtUtc, ')
          ..write('dependencyEventId: $dependencyEventId, ')
          ..write('localCreatedAtUtc: $localCreatedAtUtc, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $EventReceiptsTable extends EventReceipts
    with TableInfo<$EventReceiptsTable, EventReceipt> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $EventReceiptsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _eventIdMeta = const VerificationMeta(
    'eventId',
  );
  @override
  late final GeneratedColumn<String> eventId = GeneratedColumn<String>(
    'event_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _bodySha256HexMeta = const VerificationMeta(
    'bodySha256Hex',
  );
  @override
  late final GeneratedColumn<String> bodySha256Hex = GeneratedColumn<String>(
    'body_sha256_hex',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _resultMeta = const VerificationMeta('result');
  @override
  late final GeneratedColumn<String> result = GeneratedColumn<String>(
    'result',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _appliedMeta = const VerificationMeta(
    'applied',
  );
  @override
  late final GeneratedColumn<bool> applied = GeneratedColumn<bool>(
    'applied',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("applied" IN (0, 1))',
    ),
  );
  static const VerificationMeta _codeMeta = const VerificationMeta('code');
  @override
  late final GeneratedColumn<String> code = GeneratedColumn<String>(
    'code',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _serverReceivedAtUtcMeta =
      const VerificationMeta('serverReceivedAtUtc');
  @override
  late final GeneratedColumn<DateTime> serverReceivedAtUtc =
      GeneratedColumn<DateTime>(
        'server_received_at_utc',
        aliasedName,
        false,
        type: DriftSqlType.dateTime,
        requiredDuringInsert: true,
      );
  static const VerificationMeta _changeSeqMeta = const VerificationMeta(
    'changeSeq',
  );
  @override
  late final GeneratedColumn<int> changeSeq = GeneratedColumn<int>(
    'change_seq',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _resourceVersionMeta = const VerificationMeta(
    'resourceVersion',
  );
  @override
  late final GeneratedColumn<int> resourceVersion = GeneratedColumn<int>(
    'resource_version',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    eventId,
    bodySha256Hex,
    result,
    applied,
    code,
    serverReceivedAtUtc,
    changeSeq,
    resourceVersion,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'event_receipts';
  @override
  VerificationContext validateIntegrity(
    Insertable<EventReceipt> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('event_id')) {
      context.handle(
        _eventIdMeta,
        eventId.isAcceptableOrUnknown(data['event_id']!, _eventIdMeta),
      );
    } else if (isInserting) {
      context.missing(_eventIdMeta);
    }
    if (data.containsKey('body_sha256_hex')) {
      context.handle(
        _bodySha256HexMeta,
        bodySha256Hex.isAcceptableOrUnknown(
          data['body_sha256_hex']!,
          _bodySha256HexMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_bodySha256HexMeta);
    }
    if (data.containsKey('result')) {
      context.handle(
        _resultMeta,
        result.isAcceptableOrUnknown(data['result']!, _resultMeta),
      );
    } else if (isInserting) {
      context.missing(_resultMeta);
    }
    if (data.containsKey('applied')) {
      context.handle(
        _appliedMeta,
        applied.isAcceptableOrUnknown(data['applied']!, _appliedMeta),
      );
    } else if (isInserting) {
      context.missing(_appliedMeta);
    }
    if (data.containsKey('code')) {
      context.handle(
        _codeMeta,
        code.isAcceptableOrUnknown(data['code']!, _codeMeta),
      );
    } else if (isInserting) {
      context.missing(_codeMeta);
    }
    if (data.containsKey('server_received_at_utc')) {
      context.handle(
        _serverReceivedAtUtcMeta,
        serverReceivedAtUtc.isAcceptableOrUnknown(
          data['server_received_at_utc']!,
          _serverReceivedAtUtcMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_serverReceivedAtUtcMeta);
    }
    if (data.containsKey('change_seq')) {
      context.handle(
        _changeSeqMeta,
        changeSeq.isAcceptableOrUnknown(data['change_seq']!, _changeSeqMeta),
      );
    }
    if (data.containsKey('resource_version')) {
      context.handle(
        _resourceVersionMeta,
        resourceVersion.isAcceptableOrUnknown(
          data['resource_version']!,
          _resourceVersionMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {eventId};
  @override
  EventReceipt map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return EventReceipt(
      eventId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}event_id'],
      )!,
      bodySha256Hex: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}body_sha256_hex'],
      )!,
      result: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}result'],
      )!,
      applied: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}applied'],
      )!,
      code: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}code'],
      )!,
      serverReceivedAtUtc: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}server_received_at_utc'],
      )!,
      changeSeq: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}change_seq'],
      ),
      resourceVersion: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}resource_version'],
      ),
    );
  }

  @override
  $EventReceiptsTable createAlias(String alias) {
    return $EventReceiptsTable(attachedDatabase, alias);
  }
}

class EventReceipt extends DataClass implements Insertable<EventReceipt> {
  final String eventId;
  final String bodySha256Hex;
  final String result;
  final bool applied;
  final String code;
  final DateTime serverReceivedAtUtc;
  final int? changeSeq;
  final int? resourceVersion;
  const EventReceipt({
    required this.eventId,
    required this.bodySha256Hex,
    required this.result,
    required this.applied,
    required this.code,
    required this.serverReceivedAtUtc,
    this.changeSeq,
    this.resourceVersion,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['event_id'] = Variable<String>(eventId);
    map['body_sha256_hex'] = Variable<String>(bodySha256Hex);
    map['result'] = Variable<String>(result);
    map['applied'] = Variable<bool>(applied);
    map['code'] = Variable<String>(code);
    map['server_received_at_utc'] = Variable<DateTime>(serverReceivedAtUtc);
    if (!nullToAbsent || changeSeq != null) {
      map['change_seq'] = Variable<int>(changeSeq);
    }
    if (!nullToAbsent || resourceVersion != null) {
      map['resource_version'] = Variable<int>(resourceVersion);
    }
    return map;
  }

  EventReceiptsCompanion toCompanion(bool nullToAbsent) {
    return EventReceiptsCompanion(
      eventId: Value(eventId),
      bodySha256Hex: Value(bodySha256Hex),
      result: Value(result),
      applied: Value(applied),
      code: Value(code),
      serverReceivedAtUtc: Value(serverReceivedAtUtc),
      changeSeq: changeSeq == null && nullToAbsent
          ? const Value.absent()
          : Value(changeSeq),
      resourceVersion: resourceVersion == null && nullToAbsent
          ? const Value.absent()
          : Value(resourceVersion),
    );
  }

  factory EventReceipt.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return EventReceipt(
      eventId: serializer.fromJson<String>(json['eventId']),
      bodySha256Hex: serializer.fromJson<String>(json['bodySha256Hex']),
      result: serializer.fromJson<String>(json['result']),
      applied: serializer.fromJson<bool>(json['applied']),
      code: serializer.fromJson<String>(json['code']),
      serverReceivedAtUtc: serializer.fromJson<DateTime>(
        json['serverReceivedAtUtc'],
      ),
      changeSeq: serializer.fromJson<int?>(json['changeSeq']),
      resourceVersion: serializer.fromJson<int?>(json['resourceVersion']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'eventId': serializer.toJson<String>(eventId),
      'bodySha256Hex': serializer.toJson<String>(bodySha256Hex),
      'result': serializer.toJson<String>(result),
      'applied': serializer.toJson<bool>(applied),
      'code': serializer.toJson<String>(code),
      'serverReceivedAtUtc': serializer.toJson<DateTime>(serverReceivedAtUtc),
      'changeSeq': serializer.toJson<int?>(changeSeq),
      'resourceVersion': serializer.toJson<int?>(resourceVersion),
    };
  }

  EventReceipt copyWith({
    String? eventId,
    String? bodySha256Hex,
    String? result,
    bool? applied,
    String? code,
    DateTime? serverReceivedAtUtc,
    Value<int?> changeSeq = const Value.absent(),
    Value<int?> resourceVersion = const Value.absent(),
  }) => EventReceipt(
    eventId: eventId ?? this.eventId,
    bodySha256Hex: bodySha256Hex ?? this.bodySha256Hex,
    result: result ?? this.result,
    applied: applied ?? this.applied,
    code: code ?? this.code,
    serverReceivedAtUtc: serverReceivedAtUtc ?? this.serverReceivedAtUtc,
    changeSeq: changeSeq.present ? changeSeq.value : this.changeSeq,
    resourceVersion: resourceVersion.present
        ? resourceVersion.value
        : this.resourceVersion,
  );
  EventReceipt copyWithCompanion(EventReceiptsCompanion data) {
    return EventReceipt(
      eventId: data.eventId.present ? data.eventId.value : this.eventId,
      bodySha256Hex: data.bodySha256Hex.present
          ? data.bodySha256Hex.value
          : this.bodySha256Hex,
      result: data.result.present ? data.result.value : this.result,
      applied: data.applied.present ? data.applied.value : this.applied,
      code: data.code.present ? data.code.value : this.code,
      serverReceivedAtUtc: data.serverReceivedAtUtc.present
          ? data.serverReceivedAtUtc.value
          : this.serverReceivedAtUtc,
      changeSeq: data.changeSeq.present ? data.changeSeq.value : this.changeSeq,
      resourceVersion: data.resourceVersion.present
          ? data.resourceVersion.value
          : this.resourceVersion,
    );
  }

  @override
  String toString() {
    return (StringBuffer('EventReceipt(')
          ..write('eventId: $eventId, ')
          ..write('bodySha256Hex: $bodySha256Hex, ')
          ..write('result: $result, ')
          ..write('applied: $applied, ')
          ..write('code: $code, ')
          ..write('serverReceivedAtUtc: $serverReceivedAtUtc, ')
          ..write('changeSeq: $changeSeq, ')
          ..write('resourceVersion: $resourceVersion')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    eventId,
    bodySha256Hex,
    result,
    applied,
    code,
    serverReceivedAtUtc,
    changeSeq,
    resourceVersion,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is EventReceipt &&
          other.eventId == this.eventId &&
          other.bodySha256Hex == this.bodySha256Hex &&
          other.result == this.result &&
          other.applied == this.applied &&
          other.code == this.code &&
          other.serverReceivedAtUtc == this.serverReceivedAtUtc &&
          other.changeSeq == this.changeSeq &&
          other.resourceVersion == this.resourceVersion);
}

class EventReceiptsCompanion extends UpdateCompanion<EventReceipt> {
  final Value<String> eventId;
  final Value<String> bodySha256Hex;
  final Value<String> result;
  final Value<bool> applied;
  final Value<String> code;
  final Value<DateTime> serverReceivedAtUtc;
  final Value<int?> changeSeq;
  final Value<int?> resourceVersion;
  final Value<int> rowid;
  const EventReceiptsCompanion({
    this.eventId = const Value.absent(),
    this.bodySha256Hex = const Value.absent(),
    this.result = const Value.absent(),
    this.applied = const Value.absent(),
    this.code = const Value.absent(),
    this.serverReceivedAtUtc = const Value.absent(),
    this.changeSeq = const Value.absent(),
    this.resourceVersion = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  EventReceiptsCompanion.insert({
    required String eventId,
    required String bodySha256Hex,
    required String result,
    required bool applied,
    required String code,
    required DateTime serverReceivedAtUtc,
    this.changeSeq = const Value.absent(),
    this.resourceVersion = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : eventId = Value(eventId),
       bodySha256Hex = Value(bodySha256Hex),
       result = Value(result),
       applied = Value(applied),
       code = Value(code),
       serverReceivedAtUtc = Value(serverReceivedAtUtc);
  static Insertable<EventReceipt> custom({
    Expression<String>? eventId,
    Expression<String>? bodySha256Hex,
    Expression<String>? result,
    Expression<bool>? applied,
    Expression<String>? code,
    Expression<DateTime>? serverReceivedAtUtc,
    Expression<int>? changeSeq,
    Expression<int>? resourceVersion,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (eventId != null) 'event_id': eventId,
      if (bodySha256Hex != null) 'body_sha256_hex': bodySha256Hex,
      if (result != null) 'result': result,
      if (applied != null) 'applied': applied,
      if (code != null) 'code': code,
      if (serverReceivedAtUtc != null)
        'server_received_at_utc': serverReceivedAtUtc,
      if (changeSeq != null) 'change_seq': changeSeq,
      if (resourceVersion != null) 'resource_version': resourceVersion,
      if (rowid != null) 'rowid': rowid,
    });
  }

  EventReceiptsCompanion copyWith({
    Value<String>? eventId,
    Value<String>? bodySha256Hex,
    Value<String>? result,
    Value<bool>? applied,
    Value<String>? code,
    Value<DateTime>? serverReceivedAtUtc,
    Value<int?>? changeSeq,
    Value<int?>? resourceVersion,
    Value<int>? rowid,
  }) {
    return EventReceiptsCompanion(
      eventId: eventId ?? this.eventId,
      bodySha256Hex: bodySha256Hex ?? this.bodySha256Hex,
      result: result ?? this.result,
      applied: applied ?? this.applied,
      code: code ?? this.code,
      serverReceivedAtUtc: serverReceivedAtUtc ?? this.serverReceivedAtUtc,
      changeSeq: changeSeq ?? this.changeSeq,
      resourceVersion: resourceVersion ?? this.resourceVersion,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (eventId.present) {
      map['event_id'] = Variable<String>(eventId.value);
    }
    if (bodySha256Hex.present) {
      map['body_sha256_hex'] = Variable<String>(bodySha256Hex.value);
    }
    if (result.present) {
      map['result'] = Variable<String>(result.value);
    }
    if (applied.present) {
      map['applied'] = Variable<bool>(applied.value);
    }
    if (code.present) {
      map['code'] = Variable<String>(code.value);
    }
    if (serverReceivedAtUtc.present) {
      map['server_received_at_utc'] = Variable<DateTime>(
        serverReceivedAtUtc.value,
      );
    }
    if (changeSeq.present) {
      map['change_seq'] = Variable<int>(changeSeq.value);
    }
    if (resourceVersion.present) {
      map['resource_version'] = Variable<int>(resourceVersion.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('EventReceiptsCompanion(')
          ..write('eventId: $eventId, ')
          ..write('bodySha256Hex: $bodySha256Hex, ')
          ..write('result: $result, ')
          ..write('applied: $applied, ')
          ..write('code: $code, ')
          ..write('serverReceivedAtUtc: $serverReceivedAtUtc, ')
          ..write('changeSeq: $changeSeq, ')
          ..write('resourceVersion: $resourceVersion, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $LocalOverlaysTable extends LocalOverlays
    with TableInfo<$LocalOverlaysTable, LocalOverlay> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LocalOverlaysTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _eventIdMeta = const VerificationMeta(
    'eventId',
  );
  @override
  late final GeneratedColumn<String> eventId = GeneratedColumn<String>(
    'event_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _accountIdMeta = const VerificationMeta(
    'accountId',
  );
  @override
  late final GeneratedColumn<String> accountId = GeneratedColumn<String>(
    'account_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _modeMeta = const VerificationMeta('mode');
  @override
  late final GeneratedColumn<String> mode = GeneratedColumn<String>(
    'mode',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _entityKindMeta = const VerificationMeta(
    'entityKind',
  );
  @override
  late final GeneratedColumn<String> entityKind = GeneratedColumn<String>(
    'entity_kind',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _entityIdMeta = const VerificationMeta(
    'entityId',
  );
  @override
  late final GeneratedColumn<String> entityId = GeneratedColumn<String>(
    'entity_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _projectedStatusMeta = const VerificationMeta(
    'projectedStatus',
  );
  @override
  late final GeneratedColumn<String> projectedStatus = GeneratedColumn<String>(
    'projected_status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _awaitingPullMeta = const VerificationMeta(
    'awaitingPull',
  );
  @override
  late final GeneratedColumn<bool> awaitingPull = GeneratedColumn<bool>(
    'awaiting_pull',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("awaiting_pull" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _createdAtUtcMeta = const VerificationMeta(
    'createdAtUtc',
  );
  @override
  late final GeneratedColumn<DateTime> createdAtUtc = GeneratedColumn<DateTime>(
    'created_at_utc',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    eventId,
    accountId,
    mode,
    entityKind,
    entityId,
    projectedStatus,
    awaitingPull,
    createdAtUtc,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'local_overlays';
  @override
  VerificationContext validateIntegrity(
    Insertable<LocalOverlay> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('event_id')) {
      context.handle(
        _eventIdMeta,
        eventId.isAcceptableOrUnknown(data['event_id']!, _eventIdMeta),
      );
    } else if (isInserting) {
      context.missing(_eventIdMeta);
    }
    if (data.containsKey('account_id')) {
      context.handle(
        _accountIdMeta,
        accountId.isAcceptableOrUnknown(data['account_id']!, _accountIdMeta),
      );
    } else if (isInserting) {
      context.missing(_accountIdMeta);
    }
    if (data.containsKey('mode')) {
      context.handle(
        _modeMeta,
        mode.isAcceptableOrUnknown(data['mode']!, _modeMeta),
      );
    } else if (isInserting) {
      context.missing(_modeMeta);
    }
    if (data.containsKey('entity_kind')) {
      context.handle(
        _entityKindMeta,
        entityKind.isAcceptableOrUnknown(data['entity_kind']!, _entityKindMeta),
      );
    } else if (isInserting) {
      context.missing(_entityKindMeta);
    }
    if (data.containsKey('entity_id')) {
      context.handle(
        _entityIdMeta,
        entityId.isAcceptableOrUnknown(data['entity_id']!, _entityIdMeta),
      );
    } else if (isInserting) {
      context.missing(_entityIdMeta);
    }
    if (data.containsKey('projected_status')) {
      context.handle(
        _projectedStatusMeta,
        projectedStatus.isAcceptableOrUnknown(
          data['projected_status']!,
          _projectedStatusMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_projectedStatusMeta);
    }
    if (data.containsKey('awaiting_pull')) {
      context.handle(
        _awaitingPullMeta,
        awaitingPull.isAcceptableOrUnknown(
          data['awaiting_pull']!,
          _awaitingPullMeta,
        ),
      );
    }
    if (data.containsKey('created_at_utc')) {
      context.handle(
        _createdAtUtcMeta,
        createdAtUtc.isAcceptableOrUnknown(
          data['created_at_utc']!,
          _createdAtUtcMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_createdAtUtcMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {eventId};
  @override
  LocalOverlay map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LocalOverlay(
      eventId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}event_id'],
      )!,
      accountId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}account_id'],
      )!,
      mode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mode'],
      )!,
      entityKind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entity_kind'],
      )!,
      entityId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entity_id'],
      )!,
      projectedStatus: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}projected_status'],
      )!,
      awaitingPull: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}awaiting_pull'],
      )!,
      createdAtUtc: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at_utc'],
      )!,
    );
  }

  @override
  $LocalOverlaysTable createAlias(String alias) {
    return $LocalOverlaysTable(attachedDatabase, alias);
  }
}

class LocalOverlay extends DataClass implements Insertable<LocalOverlay> {
  final String eventId;
  final String accountId;
  final String mode;
  final String entityKind;
  final String entityId;
  final String projectedStatus;
  final bool awaitingPull;
  final DateTime createdAtUtc;
  const LocalOverlay({
    required this.eventId,
    required this.accountId,
    required this.mode,
    required this.entityKind,
    required this.entityId,
    required this.projectedStatus,
    required this.awaitingPull,
    required this.createdAtUtc,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['event_id'] = Variable<String>(eventId);
    map['account_id'] = Variable<String>(accountId);
    map['mode'] = Variable<String>(mode);
    map['entity_kind'] = Variable<String>(entityKind);
    map['entity_id'] = Variable<String>(entityId);
    map['projected_status'] = Variable<String>(projectedStatus);
    map['awaiting_pull'] = Variable<bool>(awaitingPull);
    map['created_at_utc'] = Variable<DateTime>(createdAtUtc);
    return map;
  }

  LocalOverlaysCompanion toCompanion(bool nullToAbsent) {
    return LocalOverlaysCompanion(
      eventId: Value(eventId),
      accountId: Value(accountId),
      mode: Value(mode),
      entityKind: Value(entityKind),
      entityId: Value(entityId),
      projectedStatus: Value(projectedStatus),
      awaitingPull: Value(awaitingPull),
      createdAtUtc: Value(createdAtUtc),
    );
  }

  factory LocalOverlay.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LocalOverlay(
      eventId: serializer.fromJson<String>(json['eventId']),
      accountId: serializer.fromJson<String>(json['accountId']),
      mode: serializer.fromJson<String>(json['mode']),
      entityKind: serializer.fromJson<String>(json['entityKind']),
      entityId: serializer.fromJson<String>(json['entityId']),
      projectedStatus: serializer.fromJson<String>(json['projectedStatus']),
      awaitingPull: serializer.fromJson<bool>(json['awaitingPull']),
      createdAtUtc: serializer.fromJson<DateTime>(json['createdAtUtc']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'eventId': serializer.toJson<String>(eventId),
      'accountId': serializer.toJson<String>(accountId),
      'mode': serializer.toJson<String>(mode),
      'entityKind': serializer.toJson<String>(entityKind),
      'entityId': serializer.toJson<String>(entityId),
      'projectedStatus': serializer.toJson<String>(projectedStatus),
      'awaitingPull': serializer.toJson<bool>(awaitingPull),
      'createdAtUtc': serializer.toJson<DateTime>(createdAtUtc),
    };
  }

  LocalOverlay copyWith({
    String? eventId,
    String? accountId,
    String? mode,
    String? entityKind,
    String? entityId,
    String? projectedStatus,
    bool? awaitingPull,
    DateTime? createdAtUtc,
  }) => LocalOverlay(
    eventId: eventId ?? this.eventId,
    accountId: accountId ?? this.accountId,
    mode: mode ?? this.mode,
    entityKind: entityKind ?? this.entityKind,
    entityId: entityId ?? this.entityId,
    projectedStatus: projectedStatus ?? this.projectedStatus,
    awaitingPull: awaitingPull ?? this.awaitingPull,
    createdAtUtc: createdAtUtc ?? this.createdAtUtc,
  );
  LocalOverlay copyWithCompanion(LocalOverlaysCompanion data) {
    return LocalOverlay(
      eventId: data.eventId.present ? data.eventId.value : this.eventId,
      accountId: data.accountId.present ? data.accountId.value : this.accountId,
      mode: data.mode.present ? data.mode.value : this.mode,
      entityKind: data.entityKind.present
          ? data.entityKind.value
          : this.entityKind,
      entityId: data.entityId.present ? data.entityId.value : this.entityId,
      projectedStatus: data.projectedStatus.present
          ? data.projectedStatus.value
          : this.projectedStatus,
      awaitingPull: data.awaitingPull.present
          ? data.awaitingPull.value
          : this.awaitingPull,
      createdAtUtc: data.createdAtUtc.present
          ? data.createdAtUtc.value
          : this.createdAtUtc,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LocalOverlay(')
          ..write('eventId: $eventId, ')
          ..write('accountId: $accountId, ')
          ..write('mode: $mode, ')
          ..write('entityKind: $entityKind, ')
          ..write('entityId: $entityId, ')
          ..write('projectedStatus: $projectedStatus, ')
          ..write('awaitingPull: $awaitingPull, ')
          ..write('createdAtUtc: $createdAtUtc')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    eventId,
    accountId,
    mode,
    entityKind,
    entityId,
    projectedStatus,
    awaitingPull,
    createdAtUtc,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LocalOverlay &&
          other.eventId == this.eventId &&
          other.accountId == this.accountId &&
          other.mode == this.mode &&
          other.entityKind == this.entityKind &&
          other.entityId == this.entityId &&
          other.projectedStatus == this.projectedStatus &&
          other.awaitingPull == this.awaitingPull &&
          other.createdAtUtc == this.createdAtUtc);
}

class LocalOverlaysCompanion extends UpdateCompanion<LocalOverlay> {
  final Value<String> eventId;
  final Value<String> accountId;
  final Value<String> mode;
  final Value<String> entityKind;
  final Value<String> entityId;
  final Value<String> projectedStatus;
  final Value<bool> awaitingPull;
  final Value<DateTime> createdAtUtc;
  final Value<int> rowid;
  const LocalOverlaysCompanion({
    this.eventId = const Value.absent(),
    this.accountId = const Value.absent(),
    this.mode = const Value.absent(),
    this.entityKind = const Value.absent(),
    this.entityId = const Value.absent(),
    this.projectedStatus = const Value.absent(),
    this.awaitingPull = const Value.absent(),
    this.createdAtUtc = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LocalOverlaysCompanion.insert({
    required String eventId,
    required String accountId,
    required String mode,
    required String entityKind,
    required String entityId,
    required String projectedStatus,
    this.awaitingPull = const Value.absent(),
    required DateTime createdAtUtc,
    this.rowid = const Value.absent(),
  }) : eventId = Value(eventId),
       accountId = Value(accountId),
       mode = Value(mode),
       entityKind = Value(entityKind),
       entityId = Value(entityId),
       projectedStatus = Value(projectedStatus),
       createdAtUtc = Value(createdAtUtc);
  static Insertable<LocalOverlay> custom({
    Expression<String>? eventId,
    Expression<String>? accountId,
    Expression<String>? mode,
    Expression<String>? entityKind,
    Expression<String>? entityId,
    Expression<String>? projectedStatus,
    Expression<bool>? awaitingPull,
    Expression<DateTime>? createdAtUtc,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (eventId != null) 'event_id': eventId,
      if (accountId != null) 'account_id': accountId,
      if (mode != null) 'mode': mode,
      if (entityKind != null) 'entity_kind': entityKind,
      if (entityId != null) 'entity_id': entityId,
      if (projectedStatus != null) 'projected_status': projectedStatus,
      if (awaitingPull != null) 'awaiting_pull': awaitingPull,
      if (createdAtUtc != null) 'created_at_utc': createdAtUtc,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LocalOverlaysCompanion copyWith({
    Value<String>? eventId,
    Value<String>? accountId,
    Value<String>? mode,
    Value<String>? entityKind,
    Value<String>? entityId,
    Value<String>? projectedStatus,
    Value<bool>? awaitingPull,
    Value<DateTime>? createdAtUtc,
    Value<int>? rowid,
  }) {
    return LocalOverlaysCompanion(
      eventId: eventId ?? this.eventId,
      accountId: accountId ?? this.accountId,
      mode: mode ?? this.mode,
      entityKind: entityKind ?? this.entityKind,
      entityId: entityId ?? this.entityId,
      projectedStatus: projectedStatus ?? this.projectedStatus,
      awaitingPull: awaitingPull ?? this.awaitingPull,
      createdAtUtc: createdAtUtc ?? this.createdAtUtc,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (eventId.present) {
      map['event_id'] = Variable<String>(eventId.value);
    }
    if (accountId.present) {
      map['account_id'] = Variable<String>(accountId.value);
    }
    if (mode.present) {
      map['mode'] = Variable<String>(mode.value);
    }
    if (entityKind.present) {
      map['entity_kind'] = Variable<String>(entityKind.value);
    }
    if (entityId.present) {
      map['entity_id'] = Variable<String>(entityId.value);
    }
    if (projectedStatus.present) {
      map['projected_status'] = Variable<String>(projectedStatus.value);
    }
    if (awaitingPull.present) {
      map['awaiting_pull'] = Variable<bool>(awaitingPull.value);
    }
    if (createdAtUtc.present) {
      map['created_at_utc'] = Variable<DateTime>(createdAtUtc.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LocalOverlaysCompanion(')
          ..write('eventId: $eventId, ')
          ..write('accountId: $accountId, ')
          ..write('mode: $mode, ')
          ..write('entityKind: $entityKind, ')
          ..write('entityId: $entityId, ')
          ..write('projectedStatus: $projectedStatus, ')
          ..write('awaitingPull: $awaitingPull, ')
          ..write('createdAtUtc: $createdAtUtc, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $TrustRostersTable extends TrustRosters
    with TableInfo<$TrustRostersTable, TrustRoster> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $TrustRostersTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _accountIdMeta = const VerificationMeta(
    'accountId',
  );
  @override
  late final GeneratedColumn<String> accountId = GeneratedColumn<String>(
    'account_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _keyIdMeta = const VerificationMeta('keyId');
  @override
  late final GeneratedColumn<String> keyId = GeneratedColumn<String>(
    'key_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _communityIdMeta = const VerificationMeta(
    'communityId',
  );
  @override
  late final GeneratedColumn<String> communityId = GeneratedColumn<String>(
    'community_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deviceIdMeta = const VerificationMeta(
    'deviceId',
  );
  @override
  late final GeneratedColumn<String> deviceId = GeneratedColumn<String>(
    'device_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _actorIdMeta = const VerificationMeta(
    'actorId',
  );
  @override
  late final GeneratedColumn<String> actorId = GeneratedColumn<String>(
    'actor_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _roleMeta = const VerificationMeta('role');
  @override
  late final GeneratedColumn<String> role = GeneratedColumn<String>(
    'role',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _publicKeyB64Meta = const VerificationMeta(
    'publicKeyB64',
  );
  @override
  late final GeneratedColumn<String> publicKeyB64 = GeneratedColumn<String>(
    'public_key_b64',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _leaseExpiresAtUtcMeta = const VerificationMeta(
    'leaseExpiresAtUtc',
  );
  @override
  late final GeneratedColumn<DateTime> leaseExpiresAtUtc =
      GeneratedColumn<DateTime>(
        'lease_expires_at_utc',
        aliasedName,
        false,
        type: DriftSqlType.dateTime,
        requiredDuringInsert: true,
      );
  static const VerificationMeta _rosterVersionMeta = const VerificationMeta(
    'rosterVersion',
  );
  @override
  late final GeneratedColumn<int> rosterVersion = GeneratedColumn<int>(
    'roster_version',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    accountId,
    keyId,
    communityId,
    deviceId,
    actorId,
    role,
    publicKeyB64,
    leaseExpiresAtUtc,
    rosterVersion,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'trust_rosters';
  @override
  VerificationContext validateIntegrity(
    Insertable<TrustRoster> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('account_id')) {
      context.handle(
        _accountIdMeta,
        accountId.isAcceptableOrUnknown(data['account_id']!, _accountIdMeta),
      );
    } else if (isInserting) {
      context.missing(_accountIdMeta);
    }
    if (data.containsKey('key_id')) {
      context.handle(
        _keyIdMeta,
        keyId.isAcceptableOrUnknown(data['key_id']!, _keyIdMeta),
      );
    } else if (isInserting) {
      context.missing(_keyIdMeta);
    }
    if (data.containsKey('community_id')) {
      context.handle(
        _communityIdMeta,
        communityId.isAcceptableOrUnknown(
          data['community_id']!,
          _communityIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_communityIdMeta);
    }
    if (data.containsKey('device_id')) {
      context.handle(
        _deviceIdMeta,
        deviceId.isAcceptableOrUnknown(data['device_id']!, _deviceIdMeta),
      );
    } else if (isInserting) {
      context.missing(_deviceIdMeta);
    }
    if (data.containsKey('actor_id')) {
      context.handle(
        _actorIdMeta,
        actorId.isAcceptableOrUnknown(data['actor_id']!, _actorIdMeta),
      );
    } else if (isInserting) {
      context.missing(_actorIdMeta);
    }
    if (data.containsKey('role')) {
      context.handle(
        _roleMeta,
        role.isAcceptableOrUnknown(data['role']!, _roleMeta),
      );
    } else if (isInserting) {
      context.missing(_roleMeta);
    }
    if (data.containsKey('public_key_b64')) {
      context.handle(
        _publicKeyB64Meta,
        publicKeyB64.isAcceptableOrUnknown(
          data['public_key_b64']!,
          _publicKeyB64Meta,
        ),
      );
    } else if (isInserting) {
      context.missing(_publicKeyB64Meta);
    }
    if (data.containsKey('lease_expires_at_utc')) {
      context.handle(
        _leaseExpiresAtUtcMeta,
        leaseExpiresAtUtc.isAcceptableOrUnknown(
          data['lease_expires_at_utc']!,
          _leaseExpiresAtUtcMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_leaseExpiresAtUtcMeta);
    }
    if (data.containsKey('roster_version')) {
      context.handle(
        _rosterVersionMeta,
        rosterVersion.isAcceptableOrUnknown(
          data['roster_version']!,
          _rosterVersionMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_rosterVersionMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {accountId, keyId};
  @override
  TrustRoster map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return TrustRoster(
      accountId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}account_id'],
      )!,
      keyId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}key_id'],
      )!,
      communityId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}community_id'],
      )!,
      deviceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}device_id'],
      )!,
      actorId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}actor_id'],
      )!,
      role: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}role'],
      )!,
      publicKeyB64: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}public_key_b64'],
      )!,
      leaseExpiresAtUtc: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}lease_expires_at_utc'],
      )!,
      rosterVersion: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}roster_version'],
      )!,
    );
  }

  @override
  $TrustRostersTable createAlias(String alias) {
    return $TrustRostersTable(attachedDatabase, alias);
  }
}

class TrustRoster extends DataClass implements Insertable<TrustRoster> {
  final String accountId;
  final String keyId;
  final String communityId;
  final String deviceId;
  final String actorId;
  final String role;
  final String publicKeyB64;
  final DateTime leaseExpiresAtUtc;
  final int rosterVersion;
  const TrustRoster({
    required this.accountId,
    required this.keyId,
    required this.communityId,
    required this.deviceId,
    required this.actorId,
    required this.role,
    required this.publicKeyB64,
    required this.leaseExpiresAtUtc,
    required this.rosterVersion,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['account_id'] = Variable<String>(accountId);
    map['key_id'] = Variable<String>(keyId);
    map['community_id'] = Variable<String>(communityId);
    map['device_id'] = Variable<String>(deviceId);
    map['actor_id'] = Variable<String>(actorId);
    map['role'] = Variable<String>(role);
    map['public_key_b64'] = Variable<String>(publicKeyB64);
    map['lease_expires_at_utc'] = Variable<DateTime>(leaseExpiresAtUtc);
    map['roster_version'] = Variable<int>(rosterVersion);
    return map;
  }

  TrustRostersCompanion toCompanion(bool nullToAbsent) {
    return TrustRostersCompanion(
      accountId: Value(accountId),
      keyId: Value(keyId),
      communityId: Value(communityId),
      deviceId: Value(deviceId),
      actorId: Value(actorId),
      role: Value(role),
      publicKeyB64: Value(publicKeyB64),
      leaseExpiresAtUtc: Value(leaseExpiresAtUtc),
      rosterVersion: Value(rosterVersion),
    );
  }

  factory TrustRoster.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return TrustRoster(
      accountId: serializer.fromJson<String>(json['accountId']),
      keyId: serializer.fromJson<String>(json['keyId']),
      communityId: serializer.fromJson<String>(json['communityId']),
      deviceId: serializer.fromJson<String>(json['deviceId']),
      actorId: serializer.fromJson<String>(json['actorId']),
      role: serializer.fromJson<String>(json['role']),
      publicKeyB64: serializer.fromJson<String>(json['publicKeyB64']),
      leaseExpiresAtUtc: serializer.fromJson<DateTime>(
        json['leaseExpiresAtUtc'],
      ),
      rosterVersion: serializer.fromJson<int>(json['rosterVersion']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'accountId': serializer.toJson<String>(accountId),
      'keyId': serializer.toJson<String>(keyId),
      'communityId': serializer.toJson<String>(communityId),
      'deviceId': serializer.toJson<String>(deviceId),
      'actorId': serializer.toJson<String>(actorId),
      'role': serializer.toJson<String>(role),
      'publicKeyB64': serializer.toJson<String>(publicKeyB64),
      'leaseExpiresAtUtc': serializer.toJson<DateTime>(leaseExpiresAtUtc),
      'rosterVersion': serializer.toJson<int>(rosterVersion),
    };
  }

  TrustRoster copyWith({
    String? accountId,
    String? keyId,
    String? communityId,
    String? deviceId,
    String? actorId,
    String? role,
    String? publicKeyB64,
    DateTime? leaseExpiresAtUtc,
    int? rosterVersion,
  }) => TrustRoster(
    accountId: accountId ?? this.accountId,
    keyId: keyId ?? this.keyId,
    communityId: communityId ?? this.communityId,
    deviceId: deviceId ?? this.deviceId,
    actorId: actorId ?? this.actorId,
    role: role ?? this.role,
    publicKeyB64: publicKeyB64 ?? this.publicKeyB64,
    leaseExpiresAtUtc: leaseExpiresAtUtc ?? this.leaseExpiresAtUtc,
    rosterVersion: rosterVersion ?? this.rosterVersion,
  );
  TrustRoster copyWithCompanion(TrustRostersCompanion data) {
    return TrustRoster(
      accountId: data.accountId.present ? data.accountId.value : this.accountId,
      keyId: data.keyId.present ? data.keyId.value : this.keyId,
      communityId: data.communityId.present
          ? data.communityId.value
          : this.communityId,
      deviceId: data.deviceId.present ? data.deviceId.value : this.deviceId,
      actorId: data.actorId.present ? data.actorId.value : this.actorId,
      role: data.role.present ? data.role.value : this.role,
      publicKeyB64: data.publicKeyB64.present
          ? data.publicKeyB64.value
          : this.publicKeyB64,
      leaseExpiresAtUtc: data.leaseExpiresAtUtc.present
          ? data.leaseExpiresAtUtc.value
          : this.leaseExpiresAtUtc,
      rosterVersion: data.rosterVersion.present
          ? data.rosterVersion.value
          : this.rosterVersion,
    );
  }

  @override
  String toString() {
    return (StringBuffer('TrustRoster(')
          ..write('accountId: $accountId, ')
          ..write('keyId: $keyId, ')
          ..write('communityId: $communityId, ')
          ..write('deviceId: $deviceId, ')
          ..write('actorId: $actorId, ')
          ..write('role: $role, ')
          ..write('publicKeyB64: $publicKeyB64, ')
          ..write('leaseExpiresAtUtc: $leaseExpiresAtUtc, ')
          ..write('rosterVersion: $rosterVersion')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    accountId,
    keyId,
    communityId,
    deviceId,
    actorId,
    role,
    publicKeyB64,
    leaseExpiresAtUtc,
    rosterVersion,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TrustRoster &&
          other.accountId == this.accountId &&
          other.keyId == this.keyId &&
          other.communityId == this.communityId &&
          other.deviceId == this.deviceId &&
          other.actorId == this.actorId &&
          other.role == this.role &&
          other.publicKeyB64 == this.publicKeyB64 &&
          other.leaseExpiresAtUtc == this.leaseExpiresAtUtc &&
          other.rosterVersion == this.rosterVersion);
}

class TrustRostersCompanion extends UpdateCompanion<TrustRoster> {
  final Value<String> accountId;
  final Value<String> keyId;
  final Value<String> communityId;
  final Value<String> deviceId;
  final Value<String> actorId;
  final Value<String> role;
  final Value<String> publicKeyB64;
  final Value<DateTime> leaseExpiresAtUtc;
  final Value<int> rosterVersion;
  final Value<int> rowid;
  const TrustRostersCompanion({
    this.accountId = const Value.absent(),
    this.keyId = const Value.absent(),
    this.communityId = const Value.absent(),
    this.deviceId = const Value.absent(),
    this.actorId = const Value.absent(),
    this.role = const Value.absent(),
    this.publicKeyB64 = const Value.absent(),
    this.leaseExpiresAtUtc = const Value.absent(),
    this.rosterVersion = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  TrustRostersCompanion.insert({
    required String accountId,
    required String keyId,
    required String communityId,
    required String deviceId,
    required String actorId,
    required String role,
    required String publicKeyB64,
    required DateTime leaseExpiresAtUtc,
    required int rosterVersion,
    this.rowid = const Value.absent(),
  }) : accountId = Value(accountId),
       keyId = Value(keyId),
       communityId = Value(communityId),
       deviceId = Value(deviceId),
       actorId = Value(actorId),
       role = Value(role),
       publicKeyB64 = Value(publicKeyB64),
       leaseExpiresAtUtc = Value(leaseExpiresAtUtc),
       rosterVersion = Value(rosterVersion);
  static Insertable<TrustRoster> custom({
    Expression<String>? accountId,
    Expression<String>? keyId,
    Expression<String>? communityId,
    Expression<String>? deviceId,
    Expression<String>? actorId,
    Expression<String>? role,
    Expression<String>? publicKeyB64,
    Expression<DateTime>? leaseExpiresAtUtc,
    Expression<int>? rosterVersion,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (accountId != null) 'account_id': accountId,
      if (keyId != null) 'key_id': keyId,
      if (communityId != null) 'community_id': communityId,
      if (deviceId != null) 'device_id': deviceId,
      if (actorId != null) 'actor_id': actorId,
      if (role != null) 'role': role,
      if (publicKeyB64 != null) 'public_key_b64': publicKeyB64,
      if (leaseExpiresAtUtc != null) 'lease_expires_at_utc': leaseExpiresAtUtc,
      if (rosterVersion != null) 'roster_version': rosterVersion,
      if (rowid != null) 'rowid': rowid,
    });
  }

  TrustRostersCompanion copyWith({
    Value<String>? accountId,
    Value<String>? keyId,
    Value<String>? communityId,
    Value<String>? deviceId,
    Value<String>? actorId,
    Value<String>? role,
    Value<String>? publicKeyB64,
    Value<DateTime>? leaseExpiresAtUtc,
    Value<int>? rosterVersion,
    Value<int>? rowid,
  }) {
    return TrustRostersCompanion(
      accountId: accountId ?? this.accountId,
      keyId: keyId ?? this.keyId,
      communityId: communityId ?? this.communityId,
      deviceId: deviceId ?? this.deviceId,
      actorId: actorId ?? this.actorId,
      role: role ?? this.role,
      publicKeyB64: publicKeyB64 ?? this.publicKeyB64,
      leaseExpiresAtUtc: leaseExpiresAtUtc ?? this.leaseExpiresAtUtc,
      rosterVersion: rosterVersion ?? this.rosterVersion,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (accountId.present) {
      map['account_id'] = Variable<String>(accountId.value);
    }
    if (keyId.present) {
      map['key_id'] = Variable<String>(keyId.value);
    }
    if (communityId.present) {
      map['community_id'] = Variable<String>(communityId.value);
    }
    if (deviceId.present) {
      map['device_id'] = Variable<String>(deviceId.value);
    }
    if (actorId.present) {
      map['actor_id'] = Variable<String>(actorId.value);
    }
    if (role.present) {
      map['role'] = Variable<String>(role.value);
    }
    if (publicKeyB64.present) {
      map['public_key_b64'] = Variable<String>(publicKeyB64.value);
    }
    if (leaseExpiresAtUtc.present) {
      map['lease_expires_at_utc'] = Variable<DateTime>(leaseExpiresAtUtc.value);
    }
    if (rosterVersion.present) {
      map['roster_version'] = Variable<int>(rosterVersion.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('TrustRostersCompanion(')
          ..write('accountId: $accountId, ')
          ..write('keyId: $keyId, ')
          ..write('communityId: $communityId, ')
          ..write('deviceId: $deviceId, ')
          ..write('actorId: $actorId, ')
          ..write('role: $role, ')
          ..write('publicKeyB64: $publicKeyB64, ')
          ..write('leaseExpiresAtUtc: $leaseExpiresAtUtc, ')
          ..write('rosterVersion: $rosterVersion, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SyncMetasTable extends SyncMetas
    with TableInfo<$SyncMetasTable, SyncMeta> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SyncMetasTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _accountIdMeta = const VerificationMeta(
    'accountId',
  );
  @override
  late final GeneratedColumn<String> accountId = GeneratedColumn<String>(
    'account_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _communityIdMeta = const VerificationMeta(
    'communityId',
  );
  @override
  late final GeneratedColumn<String> communityId = GeneratedColumn<String>(
    'community_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _modeMeta = const VerificationMeta('mode');
  @override
  late final GeneratedColumn<String> mode = GeneratedColumn<String>(
    'mode',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('operational'),
  );
  static const VerificationMeta _scopeEpochMeta = const VerificationMeta(
    'scopeEpoch',
  );
  @override
  late final GeneratedColumn<int> scopeEpoch = GeneratedColumn<int>(
    'scope_epoch',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _cursorMeta = const VerificationMeta('cursor');
  @override
  late final GeneratedColumn<String> cursor = GeneratedColumn<String>(
    'cursor',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _lastPushSuccessUtcMeta =
      const VerificationMeta('lastPushSuccessUtc');
  @override
  late final GeneratedColumn<DateTime> lastPushSuccessUtc =
      GeneratedColumn<DateTime>(
        'last_push_success_utc',
        aliasedName,
        true,
        type: DriftSqlType.dateTime,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _lastPullSuccessUtcMeta =
      const VerificationMeta('lastPullSuccessUtc');
  @override
  late final GeneratedColumn<DateTime> lastPullSuccessUtc =
      GeneratedColumn<DateTime>(
        'last_pull_success_utc',
        aliasedName,
        true,
        type: DriftSqlType.dateTime,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _serverTimeAnchorUtcMeta =
      const VerificationMeta('serverTimeAnchorUtc');
  @override
  late final GeneratedColumn<DateTime> serverTimeAnchorUtc =
      GeneratedColumn<DateTime>(
        'server_time_anchor_utc',
        aliasedName,
        true,
        type: DriftSqlType.dateTime,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _monotonicAnchorMsMeta = const VerificationMeta(
    'monotonicAnchorMs',
  );
  @override
  late final GeneratedColumn<int> monotonicAnchorMs = GeneratedColumn<int>(
    'monotonic_anchor_ms',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    accountId,
    communityId,
    mode,
    scopeEpoch,
    cursor,
    lastPushSuccessUtc,
    lastPullSuccessUtc,
    serverTimeAnchorUtc,
    monotonicAnchorMs,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'sync_metas';
  @override
  VerificationContext validateIntegrity(
    Insertable<SyncMeta> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('account_id')) {
      context.handle(
        _accountIdMeta,
        accountId.isAcceptableOrUnknown(data['account_id']!, _accountIdMeta),
      );
    } else if (isInserting) {
      context.missing(_accountIdMeta);
    }
    if (data.containsKey('community_id')) {
      context.handle(
        _communityIdMeta,
        communityId.isAcceptableOrUnknown(
          data['community_id']!,
          _communityIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_communityIdMeta);
    }
    if (data.containsKey('mode')) {
      context.handle(
        _modeMeta,
        mode.isAcceptableOrUnknown(data['mode']!, _modeMeta),
      );
    }
    if (data.containsKey('scope_epoch')) {
      context.handle(
        _scopeEpochMeta,
        scopeEpoch.isAcceptableOrUnknown(data['scope_epoch']!, _scopeEpochMeta),
      );
    }
    if (data.containsKey('cursor')) {
      context.handle(
        _cursorMeta,
        cursor.isAcceptableOrUnknown(data['cursor']!, _cursorMeta),
      );
    }
    if (data.containsKey('last_push_success_utc')) {
      context.handle(
        _lastPushSuccessUtcMeta,
        lastPushSuccessUtc.isAcceptableOrUnknown(
          data['last_push_success_utc']!,
          _lastPushSuccessUtcMeta,
        ),
      );
    }
    if (data.containsKey('last_pull_success_utc')) {
      context.handle(
        _lastPullSuccessUtcMeta,
        lastPullSuccessUtc.isAcceptableOrUnknown(
          data['last_pull_success_utc']!,
          _lastPullSuccessUtcMeta,
        ),
      );
    }
    if (data.containsKey('server_time_anchor_utc')) {
      context.handle(
        _serverTimeAnchorUtcMeta,
        serverTimeAnchorUtc.isAcceptableOrUnknown(
          data['server_time_anchor_utc']!,
          _serverTimeAnchorUtcMeta,
        ),
      );
    }
    if (data.containsKey('monotonic_anchor_ms')) {
      context.handle(
        _monotonicAnchorMsMeta,
        monotonicAnchorMs.isAcceptableOrUnknown(
          data['monotonic_anchor_ms']!,
          _monotonicAnchorMsMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {accountId, mode};
  @override
  SyncMeta map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SyncMeta(
      accountId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}account_id'],
      )!,
      communityId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}community_id'],
      )!,
      mode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mode'],
      )!,
      scopeEpoch: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}scope_epoch'],
      )!,
      cursor: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}cursor'],
      ),
      lastPushSuccessUtc: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}last_push_success_utc'],
      ),
      lastPullSuccessUtc: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}last_pull_success_utc'],
      ),
      serverTimeAnchorUtc: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}server_time_anchor_utc'],
      ),
      monotonicAnchorMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}monotonic_anchor_ms'],
      ),
    );
  }

  @override
  $SyncMetasTable createAlias(String alias) {
    return $SyncMetasTable(attachedDatabase, alias);
  }
}

class SyncMeta extends DataClass implements Insertable<SyncMeta> {
  final String accountId;
  final String communityId;
  final String mode;
  final int scopeEpoch;
  final String? cursor;
  final DateTime? lastPushSuccessUtc;
  final DateTime? lastPullSuccessUtc;
  final DateTime? serverTimeAnchorUtc;
  final int? monotonicAnchorMs;
  const SyncMeta({
    required this.accountId,
    required this.communityId,
    required this.mode,
    required this.scopeEpoch,
    this.cursor,
    this.lastPushSuccessUtc,
    this.lastPullSuccessUtc,
    this.serverTimeAnchorUtc,
    this.monotonicAnchorMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['account_id'] = Variable<String>(accountId);
    map['community_id'] = Variable<String>(communityId);
    map['mode'] = Variable<String>(mode);
    map['scope_epoch'] = Variable<int>(scopeEpoch);
    if (!nullToAbsent || cursor != null) {
      map['cursor'] = Variable<String>(cursor);
    }
    if (!nullToAbsent || lastPushSuccessUtc != null) {
      map['last_push_success_utc'] = Variable<DateTime>(lastPushSuccessUtc);
    }
    if (!nullToAbsent || lastPullSuccessUtc != null) {
      map['last_pull_success_utc'] = Variable<DateTime>(lastPullSuccessUtc);
    }
    if (!nullToAbsent || serverTimeAnchorUtc != null) {
      map['server_time_anchor_utc'] = Variable<DateTime>(serverTimeAnchorUtc);
    }
    if (!nullToAbsent || monotonicAnchorMs != null) {
      map['monotonic_anchor_ms'] = Variable<int>(monotonicAnchorMs);
    }
    return map;
  }

  SyncMetasCompanion toCompanion(bool nullToAbsent) {
    return SyncMetasCompanion(
      accountId: Value(accountId),
      communityId: Value(communityId),
      mode: Value(mode),
      scopeEpoch: Value(scopeEpoch),
      cursor: cursor == null && nullToAbsent
          ? const Value.absent()
          : Value(cursor),
      lastPushSuccessUtc: lastPushSuccessUtc == null && nullToAbsent
          ? const Value.absent()
          : Value(lastPushSuccessUtc),
      lastPullSuccessUtc: lastPullSuccessUtc == null && nullToAbsent
          ? const Value.absent()
          : Value(lastPullSuccessUtc),
      serverTimeAnchorUtc: serverTimeAnchorUtc == null && nullToAbsent
          ? const Value.absent()
          : Value(serverTimeAnchorUtc),
      monotonicAnchorMs: monotonicAnchorMs == null && nullToAbsent
          ? const Value.absent()
          : Value(monotonicAnchorMs),
    );
  }

  factory SyncMeta.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SyncMeta(
      accountId: serializer.fromJson<String>(json['accountId']),
      communityId: serializer.fromJson<String>(json['communityId']),
      mode: serializer.fromJson<String>(json['mode']),
      scopeEpoch: serializer.fromJson<int>(json['scopeEpoch']),
      cursor: serializer.fromJson<String?>(json['cursor']),
      lastPushSuccessUtc: serializer.fromJson<DateTime?>(
        json['lastPushSuccessUtc'],
      ),
      lastPullSuccessUtc: serializer.fromJson<DateTime?>(
        json['lastPullSuccessUtc'],
      ),
      serverTimeAnchorUtc: serializer.fromJson<DateTime?>(
        json['serverTimeAnchorUtc'],
      ),
      monotonicAnchorMs: serializer.fromJson<int?>(json['monotonicAnchorMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'accountId': serializer.toJson<String>(accountId),
      'communityId': serializer.toJson<String>(communityId),
      'mode': serializer.toJson<String>(mode),
      'scopeEpoch': serializer.toJson<int>(scopeEpoch),
      'cursor': serializer.toJson<String?>(cursor),
      'lastPushSuccessUtc': serializer.toJson<DateTime?>(lastPushSuccessUtc),
      'lastPullSuccessUtc': serializer.toJson<DateTime?>(lastPullSuccessUtc),
      'serverTimeAnchorUtc': serializer.toJson<DateTime?>(serverTimeAnchorUtc),
      'monotonicAnchorMs': serializer.toJson<int?>(monotonicAnchorMs),
    };
  }

  SyncMeta copyWith({
    String? accountId,
    String? communityId,
    String? mode,
    int? scopeEpoch,
    Value<String?> cursor = const Value.absent(),
    Value<DateTime?> lastPushSuccessUtc = const Value.absent(),
    Value<DateTime?> lastPullSuccessUtc = const Value.absent(),
    Value<DateTime?> serverTimeAnchorUtc = const Value.absent(),
    Value<int?> monotonicAnchorMs = const Value.absent(),
  }) => SyncMeta(
    accountId: accountId ?? this.accountId,
    communityId: communityId ?? this.communityId,
    mode: mode ?? this.mode,
    scopeEpoch: scopeEpoch ?? this.scopeEpoch,
    cursor: cursor.present ? cursor.value : this.cursor,
    lastPushSuccessUtc: lastPushSuccessUtc.present
        ? lastPushSuccessUtc.value
        : this.lastPushSuccessUtc,
    lastPullSuccessUtc: lastPullSuccessUtc.present
        ? lastPullSuccessUtc.value
        : this.lastPullSuccessUtc,
    serverTimeAnchorUtc: serverTimeAnchorUtc.present
        ? serverTimeAnchorUtc.value
        : this.serverTimeAnchorUtc,
    monotonicAnchorMs: monotonicAnchorMs.present
        ? monotonicAnchorMs.value
        : this.monotonicAnchorMs,
  );
  SyncMeta copyWithCompanion(SyncMetasCompanion data) {
    return SyncMeta(
      accountId: data.accountId.present ? data.accountId.value : this.accountId,
      communityId: data.communityId.present
          ? data.communityId.value
          : this.communityId,
      mode: data.mode.present ? data.mode.value : this.mode,
      scopeEpoch: data.scopeEpoch.present
          ? data.scopeEpoch.value
          : this.scopeEpoch,
      cursor: data.cursor.present ? data.cursor.value : this.cursor,
      lastPushSuccessUtc: data.lastPushSuccessUtc.present
          ? data.lastPushSuccessUtc.value
          : this.lastPushSuccessUtc,
      lastPullSuccessUtc: data.lastPullSuccessUtc.present
          ? data.lastPullSuccessUtc.value
          : this.lastPullSuccessUtc,
      serverTimeAnchorUtc: data.serverTimeAnchorUtc.present
          ? data.serverTimeAnchorUtc.value
          : this.serverTimeAnchorUtc,
      monotonicAnchorMs: data.monotonicAnchorMs.present
          ? data.monotonicAnchorMs.value
          : this.monotonicAnchorMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SyncMeta(')
          ..write('accountId: $accountId, ')
          ..write('communityId: $communityId, ')
          ..write('mode: $mode, ')
          ..write('scopeEpoch: $scopeEpoch, ')
          ..write('cursor: $cursor, ')
          ..write('lastPushSuccessUtc: $lastPushSuccessUtc, ')
          ..write('lastPullSuccessUtc: $lastPullSuccessUtc, ')
          ..write('serverTimeAnchorUtc: $serverTimeAnchorUtc, ')
          ..write('monotonicAnchorMs: $monotonicAnchorMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    accountId,
    communityId,
    mode,
    scopeEpoch,
    cursor,
    lastPushSuccessUtc,
    lastPullSuccessUtc,
    serverTimeAnchorUtc,
    monotonicAnchorMs,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SyncMeta &&
          other.accountId == this.accountId &&
          other.communityId == this.communityId &&
          other.mode == this.mode &&
          other.scopeEpoch == this.scopeEpoch &&
          other.cursor == this.cursor &&
          other.lastPushSuccessUtc == this.lastPushSuccessUtc &&
          other.lastPullSuccessUtc == this.lastPullSuccessUtc &&
          other.serverTimeAnchorUtc == this.serverTimeAnchorUtc &&
          other.monotonicAnchorMs == this.monotonicAnchorMs);
}

class SyncMetasCompanion extends UpdateCompanion<SyncMeta> {
  final Value<String> accountId;
  final Value<String> communityId;
  final Value<String> mode;
  final Value<int> scopeEpoch;
  final Value<String?> cursor;
  final Value<DateTime?> lastPushSuccessUtc;
  final Value<DateTime?> lastPullSuccessUtc;
  final Value<DateTime?> serverTimeAnchorUtc;
  final Value<int?> monotonicAnchorMs;
  final Value<int> rowid;
  const SyncMetasCompanion({
    this.accountId = const Value.absent(),
    this.communityId = const Value.absent(),
    this.mode = const Value.absent(),
    this.scopeEpoch = const Value.absent(),
    this.cursor = const Value.absent(),
    this.lastPushSuccessUtc = const Value.absent(),
    this.lastPullSuccessUtc = const Value.absent(),
    this.serverTimeAnchorUtc = const Value.absent(),
    this.monotonicAnchorMs = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SyncMetasCompanion.insert({
    required String accountId,
    required String communityId,
    this.mode = const Value.absent(),
    this.scopeEpoch = const Value.absent(),
    this.cursor = const Value.absent(),
    this.lastPushSuccessUtc = const Value.absent(),
    this.lastPullSuccessUtc = const Value.absent(),
    this.serverTimeAnchorUtc = const Value.absent(),
    this.monotonicAnchorMs = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : accountId = Value(accountId),
       communityId = Value(communityId);
  static Insertable<SyncMeta> custom({
    Expression<String>? accountId,
    Expression<String>? communityId,
    Expression<String>? mode,
    Expression<int>? scopeEpoch,
    Expression<String>? cursor,
    Expression<DateTime>? lastPushSuccessUtc,
    Expression<DateTime>? lastPullSuccessUtc,
    Expression<DateTime>? serverTimeAnchorUtc,
    Expression<int>? monotonicAnchorMs,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (accountId != null) 'account_id': accountId,
      if (communityId != null) 'community_id': communityId,
      if (mode != null) 'mode': mode,
      if (scopeEpoch != null) 'scope_epoch': scopeEpoch,
      if (cursor != null) 'cursor': cursor,
      if (lastPushSuccessUtc != null)
        'last_push_success_utc': lastPushSuccessUtc,
      if (lastPullSuccessUtc != null)
        'last_pull_success_utc': lastPullSuccessUtc,
      if (serverTimeAnchorUtc != null)
        'server_time_anchor_utc': serverTimeAnchorUtc,
      if (monotonicAnchorMs != null) 'monotonic_anchor_ms': monotonicAnchorMs,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SyncMetasCompanion copyWith({
    Value<String>? accountId,
    Value<String>? communityId,
    Value<String>? mode,
    Value<int>? scopeEpoch,
    Value<String?>? cursor,
    Value<DateTime?>? lastPushSuccessUtc,
    Value<DateTime?>? lastPullSuccessUtc,
    Value<DateTime?>? serverTimeAnchorUtc,
    Value<int?>? monotonicAnchorMs,
    Value<int>? rowid,
  }) {
    return SyncMetasCompanion(
      accountId: accountId ?? this.accountId,
      communityId: communityId ?? this.communityId,
      mode: mode ?? this.mode,
      scopeEpoch: scopeEpoch ?? this.scopeEpoch,
      cursor: cursor ?? this.cursor,
      lastPushSuccessUtc: lastPushSuccessUtc ?? this.lastPushSuccessUtc,
      lastPullSuccessUtc: lastPullSuccessUtc ?? this.lastPullSuccessUtc,
      serverTimeAnchorUtc: serverTimeAnchorUtc ?? this.serverTimeAnchorUtc,
      monotonicAnchorMs: monotonicAnchorMs ?? this.monotonicAnchorMs,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (accountId.present) {
      map['account_id'] = Variable<String>(accountId.value);
    }
    if (communityId.present) {
      map['community_id'] = Variable<String>(communityId.value);
    }
    if (mode.present) {
      map['mode'] = Variable<String>(mode.value);
    }
    if (scopeEpoch.present) {
      map['scope_epoch'] = Variable<int>(scopeEpoch.value);
    }
    if (cursor.present) {
      map['cursor'] = Variable<String>(cursor.value);
    }
    if (lastPushSuccessUtc.present) {
      map['last_push_success_utc'] = Variable<DateTime>(
        lastPushSuccessUtc.value,
      );
    }
    if (lastPullSuccessUtc.present) {
      map['last_pull_success_utc'] = Variable<DateTime>(
        lastPullSuccessUtc.value,
      );
    }
    if (serverTimeAnchorUtc.present) {
      map['server_time_anchor_utc'] = Variable<DateTime>(
        serverTimeAnchorUtc.value,
      );
    }
    if (monotonicAnchorMs.present) {
      map['monotonic_anchor_ms'] = Variable<int>(monotonicAnchorMs.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SyncMetasCompanion(')
          ..write('accountId: $accountId, ')
          ..write('communityId: $communityId, ')
          ..write('mode: $mode, ')
          ..write('scopeEpoch: $scopeEpoch, ')
          ..write('cursor: $cursor, ')
          ..write('lastPushSuccessUtc: $lastPushSuccessUtc, ')
          ..write('lastPullSuccessUtc: $lastPullSuccessUtc, ')
          ..write('serverTimeAnchorUtc: $serverTimeAnchorUtc, ')
          ..write('monotonicAnchorMs: $monotonicAnchorMs, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ScopedSyncSnapshotsTable extends ScopedSyncSnapshots
    with TableInfo<$ScopedSyncSnapshotsTable, ScopedSyncSnapshot> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ScopedSyncSnapshotsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _accountIdMeta = const VerificationMeta(
    'accountId',
  );
  @override
  late final GeneratedColumn<String> accountId = GeneratedColumn<String>(
    'account_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _communityIdMeta = const VerificationMeta(
    'communityId',
  );
  @override
  late final GeneratedColumn<String> communityId = GeneratedColumn<String>(
    'community_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _modeMeta = const VerificationMeta('mode');
  @override
  late final GeneratedColumn<String> mode = GeneratedColumn<String>(
    'mode',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _dataModeMeta = const VerificationMeta(
    'dataMode',
  );
  @override
  late final GeneratedColumn<String> dataMode = GeneratedColumn<String>(
    'data_mode',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _scopeEpochMeta = const VerificationMeta(
    'scopeEpoch',
  );
  @override
  late final GeneratedColumn<int> scopeEpoch = GeneratedColumn<int>(
    'scope_epoch',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _epochMeta = const VerificationMeta('epoch');
  @override
  late final GeneratedColumn<int> epoch = GeneratedColumn<int>(
    'epoch',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _lastSequenceMeta = const VerificationMeta(
    'lastSequence',
  );
  @override
  late final GeneratedColumn<int> lastSequence = GeneratedColumn<int>(
    'last_sequence',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _cursorMeta = const VerificationMeta('cursor');
  @override
  late final GeneratedColumn<String> cursor = GeneratedColumn<String>(
    'cursor',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _encryptedProjectionsMeta =
      const VerificationMeta('encryptedProjections');
  @override
  late final GeneratedColumn<Uint8List> encryptedProjections =
      GeneratedColumn<Uint8List>(
        'encrypted_projections',
        aliasedName,
        false,
        type: DriftSqlType.blob,
        requiredDuringInsert: true,
      );
  @override
  List<GeneratedColumn> get $columns => [
    accountId,
    communityId,
    mode,
    dataMode,
    scopeEpoch,
    epoch,
    lastSequence,
    cursor,
    encryptedProjections,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'scoped_sync_snapshots';
  @override
  VerificationContext validateIntegrity(
    Insertable<ScopedSyncSnapshot> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('account_id')) {
      context.handle(
        _accountIdMeta,
        accountId.isAcceptableOrUnknown(data['account_id']!, _accountIdMeta),
      );
    } else if (isInserting) {
      context.missing(_accountIdMeta);
    }
    if (data.containsKey('community_id')) {
      context.handle(
        _communityIdMeta,
        communityId.isAcceptableOrUnknown(
          data['community_id']!,
          _communityIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_communityIdMeta);
    }
    if (data.containsKey('mode')) {
      context.handle(
        _modeMeta,
        mode.isAcceptableOrUnknown(data['mode']!, _modeMeta),
      );
    } else if (isInserting) {
      context.missing(_modeMeta);
    }
    if (data.containsKey('data_mode')) {
      context.handle(
        _dataModeMeta,
        dataMode.isAcceptableOrUnknown(data['data_mode']!, _dataModeMeta),
      );
    } else if (isInserting) {
      context.missing(_dataModeMeta);
    }
    if (data.containsKey('scope_epoch')) {
      context.handle(
        _scopeEpochMeta,
        scopeEpoch.isAcceptableOrUnknown(data['scope_epoch']!, _scopeEpochMeta),
      );
    } else if (isInserting) {
      context.missing(_scopeEpochMeta);
    }
    if (data.containsKey('epoch')) {
      context.handle(
        _epochMeta,
        epoch.isAcceptableOrUnknown(data['epoch']!, _epochMeta),
      );
    } else if (isInserting) {
      context.missing(_epochMeta);
    }
    if (data.containsKey('last_sequence')) {
      context.handle(
        _lastSequenceMeta,
        lastSequence.isAcceptableOrUnknown(
          data['last_sequence']!,
          _lastSequenceMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_lastSequenceMeta);
    }
    if (data.containsKey('cursor')) {
      context.handle(
        _cursorMeta,
        cursor.isAcceptableOrUnknown(data['cursor']!, _cursorMeta),
      );
    } else if (isInserting) {
      context.missing(_cursorMeta);
    }
    if (data.containsKey('encrypted_projections')) {
      context.handle(
        _encryptedProjectionsMeta,
        encryptedProjections.isAcceptableOrUnknown(
          data['encrypted_projections']!,
          _encryptedProjectionsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_encryptedProjectionsMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {accountId, mode};
  @override
  ScopedSyncSnapshot map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ScopedSyncSnapshot(
      accountId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}account_id'],
      )!,
      communityId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}community_id'],
      )!,
      mode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mode'],
      )!,
      dataMode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}data_mode'],
      )!,
      scopeEpoch: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}scope_epoch'],
      )!,
      epoch: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}epoch'],
      )!,
      lastSequence: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}last_sequence'],
      )!,
      cursor: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}cursor'],
      )!,
      encryptedProjections: attachedDatabase.typeMapping.read(
        DriftSqlType.blob,
        data['${effectivePrefix}encrypted_projections'],
      )!,
    );
  }

  @override
  $ScopedSyncSnapshotsTable createAlias(String alias) {
    return $ScopedSyncSnapshotsTable(attachedDatabase, alias);
  }
}

class ScopedSyncSnapshot extends DataClass
    implements Insertable<ScopedSyncSnapshot> {
  final String accountId;
  final String communityId;
  final String mode;
  final String dataMode;
  final int scopeEpoch;
  final int epoch;
  final int lastSequence;
  final String cursor;
  final Uint8List encryptedProjections;
  const ScopedSyncSnapshot({
    required this.accountId,
    required this.communityId,
    required this.mode,
    required this.dataMode,
    required this.scopeEpoch,
    required this.epoch,
    required this.lastSequence,
    required this.cursor,
    required this.encryptedProjections,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['account_id'] = Variable<String>(accountId);
    map['community_id'] = Variable<String>(communityId);
    map['mode'] = Variable<String>(mode);
    map['data_mode'] = Variable<String>(dataMode);
    map['scope_epoch'] = Variable<int>(scopeEpoch);
    map['epoch'] = Variable<int>(epoch);
    map['last_sequence'] = Variable<int>(lastSequence);
    map['cursor'] = Variable<String>(cursor);
    map['encrypted_projections'] = Variable<Uint8List>(encryptedProjections);
    return map;
  }

  ScopedSyncSnapshotsCompanion toCompanion(bool nullToAbsent) {
    return ScopedSyncSnapshotsCompanion(
      accountId: Value(accountId),
      communityId: Value(communityId),
      mode: Value(mode),
      dataMode: Value(dataMode),
      scopeEpoch: Value(scopeEpoch),
      epoch: Value(epoch),
      lastSequence: Value(lastSequence),
      cursor: Value(cursor),
      encryptedProjections: Value(encryptedProjections),
    );
  }

  factory ScopedSyncSnapshot.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ScopedSyncSnapshot(
      accountId: serializer.fromJson<String>(json['accountId']),
      communityId: serializer.fromJson<String>(json['communityId']),
      mode: serializer.fromJson<String>(json['mode']),
      dataMode: serializer.fromJson<String>(json['dataMode']),
      scopeEpoch: serializer.fromJson<int>(json['scopeEpoch']),
      epoch: serializer.fromJson<int>(json['epoch']),
      lastSequence: serializer.fromJson<int>(json['lastSequence']),
      cursor: serializer.fromJson<String>(json['cursor']),
      encryptedProjections: serializer.fromJson<Uint8List>(
        json['encryptedProjections'],
      ),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'accountId': serializer.toJson<String>(accountId),
      'communityId': serializer.toJson<String>(communityId),
      'mode': serializer.toJson<String>(mode),
      'dataMode': serializer.toJson<String>(dataMode),
      'scopeEpoch': serializer.toJson<int>(scopeEpoch),
      'epoch': serializer.toJson<int>(epoch),
      'lastSequence': serializer.toJson<int>(lastSequence),
      'cursor': serializer.toJson<String>(cursor),
      'encryptedProjections': serializer.toJson<Uint8List>(
        encryptedProjections,
      ),
    };
  }

  ScopedSyncSnapshot copyWith({
    String? accountId,
    String? communityId,
    String? mode,
    String? dataMode,
    int? scopeEpoch,
    int? epoch,
    int? lastSequence,
    String? cursor,
    Uint8List? encryptedProjections,
  }) => ScopedSyncSnapshot(
    accountId: accountId ?? this.accountId,
    communityId: communityId ?? this.communityId,
    mode: mode ?? this.mode,
    dataMode: dataMode ?? this.dataMode,
    scopeEpoch: scopeEpoch ?? this.scopeEpoch,
    epoch: epoch ?? this.epoch,
    lastSequence: lastSequence ?? this.lastSequence,
    cursor: cursor ?? this.cursor,
    encryptedProjections: encryptedProjections ?? this.encryptedProjections,
  );
  ScopedSyncSnapshot copyWithCompanion(ScopedSyncSnapshotsCompanion data) {
    return ScopedSyncSnapshot(
      accountId: data.accountId.present ? data.accountId.value : this.accountId,
      communityId: data.communityId.present
          ? data.communityId.value
          : this.communityId,
      mode: data.mode.present ? data.mode.value : this.mode,
      dataMode: data.dataMode.present ? data.dataMode.value : this.dataMode,
      scopeEpoch: data.scopeEpoch.present
          ? data.scopeEpoch.value
          : this.scopeEpoch,
      epoch: data.epoch.present ? data.epoch.value : this.epoch,
      lastSequence: data.lastSequence.present
          ? data.lastSequence.value
          : this.lastSequence,
      cursor: data.cursor.present ? data.cursor.value : this.cursor,
      encryptedProjections: data.encryptedProjections.present
          ? data.encryptedProjections.value
          : this.encryptedProjections,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ScopedSyncSnapshot(')
          ..write('accountId: $accountId, ')
          ..write('communityId: $communityId, ')
          ..write('mode: $mode, ')
          ..write('dataMode: $dataMode, ')
          ..write('scopeEpoch: $scopeEpoch, ')
          ..write('epoch: $epoch, ')
          ..write('lastSequence: $lastSequence, ')
          ..write('cursor: $cursor, ')
          ..write('encryptedProjections: $encryptedProjections')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    accountId,
    communityId,
    mode,
    dataMode,
    scopeEpoch,
    epoch,
    lastSequence,
    cursor,
    $driftBlobEquality.hash(encryptedProjections),
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ScopedSyncSnapshot &&
          other.accountId == this.accountId &&
          other.communityId == this.communityId &&
          other.mode == this.mode &&
          other.dataMode == this.dataMode &&
          other.scopeEpoch == this.scopeEpoch &&
          other.epoch == this.epoch &&
          other.lastSequence == this.lastSequence &&
          other.cursor == this.cursor &&
          $driftBlobEquality.equals(
            other.encryptedProjections,
            this.encryptedProjections,
          ));
}

class ScopedSyncSnapshotsCompanion extends UpdateCompanion<ScopedSyncSnapshot> {
  final Value<String> accountId;
  final Value<String> communityId;
  final Value<String> mode;
  final Value<String> dataMode;
  final Value<int> scopeEpoch;
  final Value<int> epoch;
  final Value<int> lastSequence;
  final Value<String> cursor;
  final Value<Uint8List> encryptedProjections;
  final Value<int> rowid;
  const ScopedSyncSnapshotsCompanion({
    this.accountId = const Value.absent(),
    this.communityId = const Value.absent(),
    this.mode = const Value.absent(),
    this.dataMode = const Value.absent(),
    this.scopeEpoch = const Value.absent(),
    this.epoch = const Value.absent(),
    this.lastSequence = const Value.absent(),
    this.cursor = const Value.absent(),
    this.encryptedProjections = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ScopedSyncSnapshotsCompanion.insert({
    required String accountId,
    required String communityId,
    required String mode,
    required String dataMode,
    required int scopeEpoch,
    required int epoch,
    required int lastSequence,
    required String cursor,
    required Uint8List encryptedProjections,
    this.rowid = const Value.absent(),
  }) : accountId = Value(accountId),
       communityId = Value(communityId),
       mode = Value(mode),
       dataMode = Value(dataMode),
       scopeEpoch = Value(scopeEpoch),
       epoch = Value(epoch),
       lastSequence = Value(lastSequence),
       cursor = Value(cursor),
       encryptedProjections = Value(encryptedProjections);
  static Insertable<ScopedSyncSnapshot> custom({
    Expression<String>? accountId,
    Expression<String>? communityId,
    Expression<String>? mode,
    Expression<String>? dataMode,
    Expression<int>? scopeEpoch,
    Expression<int>? epoch,
    Expression<int>? lastSequence,
    Expression<String>? cursor,
    Expression<Uint8List>? encryptedProjections,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (accountId != null) 'account_id': accountId,
      if (communityId != null) 'community_id': communityId,
      if (mode != null) 'mode': mode,
      if (dataMode != null) 'data_mode': dataMode,
      if (scopeEpoch != null) 'scope_epoch': scopeEpoch,
      if (epoch != null) 'epoch': epoch,
      if (lastSequence != null) 'last_sequence': lastSequence,
      if (cursor != null) 'cursor': cursor,
      if (encryptedProjections != null)
        'encrypted_projections': encryptedProjections,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ScopedSyncSnapshotsCompanion copyWith({
    Value<String>? accountId,
    Value<String>? communityId,
    Value<String>? mode,
    Value<String>? dataMode,
    Value<int>? scopeEpoch,
    Value<int>? epoch,
    Value<int>? lastSequence,
    Value<String>? cursor,
    Value<Uint8List>? encryptedProjections,
    Value<int>? rowid,
  }) {
    return ScopedSyncSnapshotsCompanion(
      accountId: accountId ?? this.accountId,
      communityId: communityId ?? this.communityId,
      mode: mode ?? this.mode,
      dataMode: dataMode ?? this.dataMode,
      scopeEpoch: scopeEpoch ?? this.scopeEpoch,
      epoch: epoch ?? this.epoch,
      lastSequence: lastSequence ?? this.lastSequence,
      cursor: cursor ?? this.cursor,
      encryptedProjections: encryptedProjections ?? this.encryptedProjections,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (accountId.present) {
      map['account_id'] = Variable<String>(accountId.value);
    }
    if (communityId.present) {
      map['community_id'] = Variable<String>(communityId.value);
    }
    if (mode.present) {
      map['mode'] = Variable<String>(mode.value);
    }
    if (dataMode.present) {
      map['data_mode'] = Variable<String>(dataMode.value);
    }
    if (scopeEpoch.present) {
      map['scope_epoch'] = Variable<int>(scopeEpoch.value);
    }
    if (epoch.present) {
      map['epoch'] = Variable<int>(epoch.value);
    }
    if (lastSequence.present) {
      map['last_sequence'] = Variable<int>(lastSequence.value);
    }
    if (cursor.present) {
      map['cursor'] = Variable<String>(cursor.value);
    }
    if (encryptedProjections.present) {
      map['encrypted_projections'] = Variable<Uint8List>(
        encryptedProjections.value,
      );
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ScopedSyncSnapshotsCompanion(')
          ..write('accountId: $accountId, ')
          ..write('communityId: $communityId, ')
          ..write('mode: $mode, ')
          ..write('dataMode: $dataMode, ')
          ..write('scopeEpoch: $scopeEpoch, ')
          ..write('epoch: $epoch, ')
          ..write('lastSequence: $lastSequence, ')
          ..write('cursor: $cursor, ')
          ..write('encryptedProjections: $encryptedProjections, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $InboxItemsTable extends InboxItems
    with TableInfo<$InboxItemsTable, InboxItem> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $InboxItemsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _itemIdMeta = const VerificationMeta('itemId');
  @override
  late final GeneratedColumn<String> itemId = GeneratedColumn<String>(
    'item_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _accountIdMeta = const VerificationMeta(
    'accountId',
  );
  @override
  late final GeneratedColumn<String> accountId = GeneratedColumn<String>(
    'account_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _modeMeta = const VerificationMeta('mode');
  @override
  late final GeneratedColumn<String> mode = GeneratedColumn<String>(
    'mode',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('operational'),
  );
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  @override
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
    'kind',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _bodyMeta = const VerificationMeta('body');
  @override
  late final GeneratedColumn<String> body = GeneratedColumn<String>(
    'body',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtUtcMeta = const VerificationMeta(
    'createdAtUtc',
  );
  @override
  late final GeneratedColumn<DateTime> createdAtUtc = GeneratedColumn<DateTime>(
    'created_at_utc',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _readAtUtcMeta = const VerificationMeta(
    'readAtUtc',
  );
  @override
  late final GeneratedColumn<DateTime> readAtUtc = GeneratedColumn<DateTime>(
    'read_at_utc',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    itemId,
    accountId,
    mode,
    kind,
    title,
    body,
    createdAtUtc,
    readAtUtc,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'inbox_items';
  @override
  VerificationContext validateIntegrity(
    Insertable<InboxItem> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('item_id')) {
      context.handle(
        _itemIdMeta,
        itemId.isAcceptableOrUnknown(data['item_id']!, _itemIdMeta),
      );
    } else if (isInserting) {
      context.missing(_itemIdMeta);
    }
    if (data.containsKey('account_id')) {
      context.handle(
        _accountIdMeta,
        accountId.isAcceptableOrUnknown(data['account_id']!, _accountIdMeta),
      );
    } else if (isInserting) {
      context.missing(_accountIdMeta);
    }
    if (data.containsKey('mode')) {
      context.handle(
        _modeMeta,
        mode.isAcceptableOrUnknown(data['mode']!, _modeMeta),
      );
    }
    if (data.containsKey('kind')) {
      context.handle(
        _kindMeta,
        kind.isAcceptableOrUnknown(data['kind']!, _kindMeta),
      );
    } else if (isInserting) {
      context.missing(_kindMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('body')) {
      context.handle(
        _bodyMeta,
        body.isAcceptableOrUnknown(data['body']!, _bodyMeta),
      );
    } else if (isInserting) {
      context.missing(_bodyMeta);
    }
    if (data.containsKey('created_at_utc')) {
      context.handle(
        _createdAtUtcMeta,
        createdAtUtc.isAcceptableOrUnknown(
          data['created_at_utc']!,
          _createdAtUtcMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_createdAtUtcMeta);
    }
    if (data.containsKey('read_at_utc')) {
      context.handle(
        _readAtUtcMeta,
        readAtUtc.isAcceptableOrUnknown(data['read_at_utc']!, _readAtUtcMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {accountId, mode, itemId};
  @override
  InboxItem map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return InboxItem(
      itemId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}item_id'],
      )!,
      accountId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}account_id'],
      )!,
      mode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mode'],
      )!,
      kind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kind'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      body: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}body'],
      )!,
      createdAtUtc: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at_utc'],
      )!,
      readAtUtc: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}read_at_utc'],
      ),
    );
  }

  @override
  $InboxItemsTable createAlias(String alias) {
    return $InboxItemsTable(attachedDatabase, alias);
  }
}

class InboxItem extends DataClass implements Insertable<InboxItem> {
  final String itemId;
  final String accountId;
  final String mode;
  final String kind;
  final String title;
  final String body;
  final DateTime createdAtUtc;
  final DateTime? readAtUtc;
  const InboxItem({
    required this.itemId,
    required this.accountId,
    required this.mode,
    required this.kind,
    required this.title,
    required this.body,
    required this.createdAtUtc,
    this.readAtUtc,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['item_id'] = Variable<String>(itemId);
    map['account_id'] = Variable<String>(accountId);
    map['mode'] = Variable<String>(mode);
    map['kind'] = Variable<String>(kind);
    map['title'] = Variable<String>(title);
    map['body'] = Variable<String>(body);
    map['created_at_utc'] = Variable<DateTime>(createdAtUtc);
    if (!nullToAbsent || readAtUtc != null) {
      map['read_at_utc'] = Variable<DateTime>(readAtUtc);
    }
    return map;
  }

  InboxItemsCompanion toCompanion(bool nullToAbsent) {
    return InboxItemsCompanion(
      itemId: Value(itemId),
      accountId: Value(accountId),
      mode: Value(mode),
      kind: Value(kind),
      title: Value(title),
      body: Value(body),
      createdAtUtc: Value(createdAtUtc),
      readAtUtc: readAtUtc == null && nullToAbsent
          ? const Value.absent()
          : Value(readAtUtc),
    );
  }

  factory InboxItem.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return InboxItem(
      itemId: serializer.fromJson<String>(json['itemId']),
      accountId: serializer.fromJson<String>(json['accountId']),
      mode: serializer.fromJson<String>(json['mode']),
      kind: serializer.fromJson<String>(json['kind']),
      title: serializer.fromJson<String>(json['title']),
      body: serializer.fromJson<String>(json['body']),
      createdAtUtc: serializer.fromJson<DateTime>(json['createdAtUtc']),
      readAtUtc: serializer.fromJson<DateTime?>(json['readAtUtc']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'itemId': serializer.toJson<String>(itemId),
      'accountId': serializer.toJson<String>(accountId),
      'mode': serializer.toJson<String>(mode),
      'kind': serializer.toJson<String>(kind),
      'title': serializer.toJson<String>(title),
      'body': serializer.toJson<String>(body),
      'createdAtUtc': serializer.toJson<DateTime>(createdAtUtc),
      'readAtUtc': serializer.toJson<DateTime?>(readAtUtc),
    };
  }

  InboxItem copyWith({
    String? itemId,
    String? accountId,
    String? mode,
    String? kind,
    String? title,
    String? body,
    DateTime? createdAtUtc,
    Value<DateTime?> readAtUtc = const Value.absent(),
  }) => InboxItem(
    itemId: itemId ?? this.itemId,
    accountId: accountId ?? this.accountId,
    mode: mode ?? this.mode,
    kind: kind ?? this.kind,
    title: title ?? this.title,
    body: body ?? this.body,
    createdAtUtc: createdAtUtc ?? this.createdAtUtc,
    readAtUtc: readAtUtc.present ? readAtUtc.value : this.readAtUtc,
  );
  InboxItem copyWithCompanion(InboxItemsCompanion data) {
    return InboxItem(
      itemId: data.itemId.present ? data.itemId.value : this.itemId,
      accountId: data.accountId.present ? data.accountId.value : this.accountId,
      mode: data.mode.present ? data.mode.value : this.mode,
      kind: data.kind.present ? data.kind.value : this.kind,
      title: data.title.present ? data.title.value : this.title,
      body: data.body.present ? data.body.value : this.body,
      createdAtUtc: data.createdAtUtc.present
          ? data.createdAtUtc.value
          : this.createdAtUtc,
      readAtUtc: data.readAtUtc.present ? data.readAtUtc.value : this.readAtUtc,
    );
  }

  @override
  String toString() {
    return (StringBuffer('InboxItem(')
          ..write('itemId: $itemId, ')
          ..write('accountId: $accountId, ')
          ..write('mode: $mode, ')
          ..write('kind: $kind, ')
          ..write('title: $title, ')
          ..write('body: $body, ')
          ..write('createdAtUtc: $createdAtUtc, ')
          ..write('readAtUtc: $readAtUtc')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    itemId,
    accountId,
    mode,
    kind,
    title,
    body,
    createdAtUtc,
    readAtUtc,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is InboxItem &&
          other.itemId == this.itemId &&
          other.accountId == this.accountId &&
          other.mode == this.mode &&
          other.kind == this.kind &&
          other.title == this.title &&
          other.body == this.body &&
          other.createdAtUtc == this.createdAtUtc &&
          other.readAtUtc == this.readAtUtc);
}

class InboxItemsCompanion extends UpdateCompanion<InboxItem> {
  final Value<String> itemId;
  final Value<String> accountId;
  final Value<String> mode;
  final Value<String> kind;
  final Value<String> title;
  final Value<String> body;
  final Value<DateTime> createdAtUtc;
  final Value<DateTime?> readAtUtc;
  final Value<int> rowid;
  const InboxItemsCompanion({
    this.itemId = const Value.absent(),
    this.accountId = const Value.absent(),
    this.mode = const Value.absent(),
    this.kind = const Value.absent(),
    this.title = const Value.absent(),
    this.body = const Value.absent(),
    this.createdAtUtc = const Value.absent(),
    this.readAtUtc = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  InboxItemsCompanion.insert({
    required String itemId,
    required String accountId,
    this.mode = const Value.absent(),
    required String kind,
    required String title,
    required String body,
    required DateTime createdAtUtc,
    this.readAtUtc = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : itemId = Value(itemId),
       accountId = Value(accountId),
       kind = Value(kind),
       title = Value(title),
       body = Value(body),
       createdAtUtc = Value(createdAtUtc);
  static Insertable<InboxItem> custom({
    Expression<String>? itemId,
    Expression<String>? accountId,
    Expression<String>? mode,
    Expression<String>? kind,
    Expression<String>? title,
    Expression<String>? body,
    Expression<DateTime>? createdAtUtc,
    Expression<DateTime>? readAtUtc,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (itemId != null) 'item_id': itemId,
      if (accountId != null) 'account_id': accountId,
      if (mode != null) 'mode': mode,
      if (kind != null) 'kind': kind,
      if (title != null) 'title': title,
      if (body != null) 'body': body,
      if (createdAtUtc != null) 'created_at_utc': createdAtUtc,
      if (readAtUtc != null) 'read_at_utc': readAtUtc,
      if (rowid != null) 'rowid': rowid,
    });
  }

  InboxItemsCompanion copyWith({
    Value<String>? itemId,
    Value<String>? accountId,
    Value<String>? mode,
    Value<String>? kind,
    Value<String>? title,
    Value<String>? body,
    Value<DateTime>? createdAtUtc,
    Value<DateTime?>? readAtUtc,
    Value<int>? rowid,
  }) {
    return InboxItemsCompanion(
      itemId: itemId ?? this.itemId,
      accountId: accountId ?? this.accountId,
      mode: mode ?? this.mode,
      kind: kind ?? this.kind,
      title: title ?? this.title,
      body: body ?? this.body,
      createdAtUtc: createdAtUtc ?? this.createdAtUtc,
      readAtUtc: readAtUtc ?? this.readAtUtc,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (itemId.present) {
      map['item_id'] = Variable<String>(itemId.value);
    }
    if (accountId.present) {
      map['account_id'] = Variable<String>(accountId.value);
    }
    if (mode.present) {
      map['mode'] = Variable<String>(mode.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (body.present) {
      map['body'] = Variable<String>(body.value);
    }
    if (createdAtUtc.present) {
      map['created_at_utc'] = Variable<DateTime>(createdAtUtc.value);
    }
    if (readAtUtc.present) {
      map['read_at_utc'] = Variable<DateTime>(readAtUtc.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('InboxItemsCompanion(')
          ..write('itemId: $itemId, ')
          ..write('accountId: $accountId, ')
          ..write('mode: $mode, ')
          ..write('kind: $kind, ')
          ..write('title: $title, ')
          ..write('body: $body, ')
          ..write('createdAtUtc: $createdAtUtc, ')
          ..write('readAtUtc: $readAtUtc, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $PublicRoadGraphsTable extends PublicRoadGraphs
    with TableInfo<$PublicRoadGraphsTable, PublicRoadGraph> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PublicRoadGraphsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _communityIdMeta = const VerificationMeta(
    'communityId',
  );
  @override
  late final GeneratedColumn<String> communityId = GeneratedColumn<String>(
    'community_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _modeMeta = const VerificationMeta('mode');
  @override
  late final GeneratedColumn<String> mode = GeneratedColumn<String>(
    'mode',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _dataModeMeta = const VerificationMeta(
    'dataMode',
  );
  @override
  late final GeneratedColumn<String> dataMode = GeneratedColumn<String>(
    'data_mode',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _graphVersionMeta = const VerificationMeta(
    'graphVersion',
  );
  @override
  late final GeneratedColumn<int> graphVersion = GeneratedColumn<int>(
    'graph_version',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _routingRevisionMeta = const VerificationMeta(
    'routingRevision',
  );
  @override
  late final GeneratedColumn<int> routingRevision = GeneratedColumn<int>(
    'routing_revision',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sourceLabelMeta = const VerificationMeta(
    'sourceLabel',
  );
  @override
  late final GeneratedColumn<String> sourceLabel = GeneratedColumn<String>(
    'source_label',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _asOfUtcMeta = const VerificationMeta(
    'asOfUtc',
  );
  @override
  late final GeneratedColumn<DateTime> asOfUtc = GeneratedColumn<DateTime>(
    'as_of_utc',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadJsonMeta = const VerificationMeta(
    'payloadJson',
  );
  @override
  late final GeneratedColumn<String> payloadJson = GeneratedColumn<String>(
    'payload_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _cachedAtUtcMeta = const VerificationMeta(
    'cachedAtUtc',
  );
  @override
  late final GeneratedColumn<DateTime> cachedAtUtc = GeneratedColumn<DateTime>(
    'cached_at_utc',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    communityId,
    mode,
    dataMode,
    graphVersion,
    routingRevision,
    sourceLabel,
    asOfUtc,
    payloadJson,
    cachedAtUtc,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'public_road_graphs';
  @override
  VerificationContext validateIntegrity(
    Insertable<PublicRoadGraph> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('community_id')) {
      context.handle(
        _communityIdMeta,
        communityId.isAcceptableOrUnknown(
          data['community_id']!,
          _communityIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_communityIdMeta);
    }
    if (data.containsKey('mode')) {
      context.handle(
        _modeMeta,
        mode.isAcceptableOrUnknown(data['mode']!, _modeMeta),
      );
    } else if (isInserting) {
      context.missing(_modeMeta);
    }
    if (data.containsKey('data_mode')) {
      context.handle(
        _dataModeMeta,
        dataMode.isAcceptableOrUnknown(data['data_mode']!, _dataModeMeta),
      );
    } else if (isInserting) {
      context.missing(_dataModeMeta);
    }
    if (data.containsKey('graph_version')) {
      context.handle(
        _graphVersionMeta,
        graphVersion.isAcceptableOrUnknown(
          data['graph_version']!,
          _graphVersionMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_graphVersionMeta);
    }
    if (data.containsKey('routing_revision')) {
      context.handle(
        _routingRevisionMeta,
        routingRevision.isAcceptableOrUnknown(
          data['routing_revision']!,
          _routingRevisionMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_routingRevisionMeta);
    }
    if (data.containsKey('source_label')) {
      context.handle(
        _sourceLabelMeta,
        sourceLabel.isAcceptableOrUnknown(
          data['source_label']!,
          _sourceLabelMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_sourceLabelMeta);
    }
    if (data.containsKey('as_of_utc')) {
      context.handle(
        _asOfUtcMeta,
        asOfUtc.isAcceptableOrUnknown(data['as_of_utc']!, _asOfUtcMeta),
      );
    } else if (isInserting) {
      context.missing(_asOfUtcMeta);
    }
    if (data.containsKey('payload_json')) {
      context.handle(
        _payloadJsonMeta,
        payloadJson.isAcceptableOrUnknown(
          data['payload_json']!,
          _payloadJsonMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_payloadJsonMeta);
    }
    if (data.containsKey('cached_at_utc')) {
      context.handle(
        _cachedAtUtcMeta,
        cachedAtUtc.isAcceptableOrUnknown(
          data['cached_at_utc']!,
          _cachedAtUtcMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_cachedAtUtcMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {mode, dataMode};
  @override
  PublicRoadGraph map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PublicRoadGraph(
      communityId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}community_id'],
      )!,
      mode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mode'],
      )!,
      dataMode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}data_mode'],
      )!,
      graphVersion: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}graph_version'],
      )!,
      routingRevision: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}routing_revision'],
      )!,
      sourceLabel: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source_label'],
      )!,
      asOfUtc: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}as_of_utc'],
      )!,
      payloadJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload_json'],
      )!,
      cachedAtUtc: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}cached_at_utc'],
      )!,
    );
  }

  @override
  $PublicRoadGraphsTable createAlias(String alias) {
    return $PublicRoadGraphsTable(attachedDatabase, alias);
  }
}

class PublicRoadGraph extends DataClass implements Insertable<PublicRoadGraph> {
  final String communityId;
  final String mode;
  final String dataMode;
  final int graphVersion;
  final int routingRevision;
  final String sourceLabel;
  final DateTime asOfUtc;
  final String payloadJson;
  final DateTime cachedAtUtc;
  const PublicRoadGraph({
    required this.communityId,
    required this.mode,
    required this.dataMode,
    required this.graphVersion,
    required this.routingRevision,
    required this.sourceLabel,
    required this.asOfUtc,
    required this.payloadJson,
    required this.cachedAtUtc,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['community_id'] = Variable<String>(communityId);
    map['mode'] = Variable<String>(mode);
    map['data_mode'] = Variable<String>(dataMode);
    map['graph_version'] = Variable<int>(graphVersion);
    map['routing_revision'] = Variable<int>(routingRevision);
    map['source_label'] = Variable<String>(sourceLabel);
    map['as_of_utc'] = Variable<DateTime>(asOfUtc);
    map['payload_json'] = Variable<String>(payloadJson);
    map['cached_at_utc'] = Variable<DateTime>(cachedAtUtc);
    return map;
  }

  PublicRoadGraphsCompanion toCompanion(bool nullToAbsent) {
    return PublicRoadGraphsCompanion(
      communityId: Value(communityId),
      mode: Value(mode),
      dataMode: Value(dataMode),
      graphVersion: Value(graphVersion),
      routingRevision: Value(routingRevision),
      sourceLabel: Value(sourceLabel),
      asOfUtc: Value(asOfUtc),
      payloadJson: Value(payloadJson),
      cachedAtUtc: Value(cachedAtUtc),
    );
  }

  factory PublicRoadGraph.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PublicRoadGraph(
      communityId: serializer.fromJson<String>(json['communityId']),
      mode: serializer.fromJson<String>(json['mode']),
      dataMode: serializer.fromJson<String>(json['dataMode']),
      graphVersion: serializer.fromJson<int>(json['graphVersion']),
      routingRevision: serializer.fromJson<int>(json['routingRevision']),
      sourceLabel: serializer.fromJson<String>(json['sourceLabel']),
      asOfUtc: serializer.fromJson<DateTime>(json['asOfUtc']),
      payloadJson: serializer.fromJson<String>(json['payloadJson']),
      cachedAtUtc: serializer.fromJson<DateTime>(json['cachedAtUtc']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'communityId': serializer.toJson<String>(communityId),
      'mode': serializer.toJson<String>(mode),
      'dataMode': serializer.toJson<String>(dataMode),
      'graphVersion': serializer.toJson<int>(graphVersion),
      'routingRevision': serializer.toJson<int>(routingRevision),
      'sourceLabel': serializer.toJson<String>(sourceLabel),
      'asOfUtc': serializer.toJson<DateTime>(asOfUtc),
      'payloadJson': serializer.toJson<String>(payloadJson),
      'cachedAtUtc': serializer.toJson<DateTime>(cachedAtUtc),
    };
  }

  PublicRoadGraph copyWith({
    String? communityId,
    String? mode,
    String? dataMode,
    int? graphVersion,
    int? routingRevision,
    String? sourceLabel,
    DateTime? asOfUtc,
    String? payloadJson,
    DateTime? cachedAtUtc,
  }) => PublicRoadGraph(
    communityId: communityId ?? this.communityId,
    mode: mode ?? this.mode,
    dataMode: dataMode ?? this.dataMode,
    graphVersion: graphVersion ?? this.graphVersion,
    routingRevision: routingRevision ?? this.routingRevision,
    sourceLabel: sourceLabel ?? this.sourceLabel,
    asOfUtc: asOfUtc ?? this.asOfUtc,
    payloadJson: payloadJson ?? this.payloadJson,
    cachedAtUtc: cachedAtUtc ?? this.cachedAtUtc,
  );
  PublicRoadGraph copyWithCompanion(PublicRoadGraphsCompanion data) {
    return PublicRoadGraph(
      communityId: data.communityId.present
          ? data.communityId.value
          : this.communityId,
      mode: data.mode.present ? data.mode.value : this.mode,
      dataMode: data.dataMode.present ? data.dataMode.value : this.dataMode,
      graphVersion: data.graphVersion.present
          ? data.graphVersion.value
          : this.graphVersion,
      routingRevision: data.routingRevision.present
          ? data.routingRevision.value
          : this.routingRevision,
      sourceLabel: data.sourceLabel.present
          ? data.sourceLabel.value
          : this.sourceLabel,
      asOfUtc: data.asOfUtc.present ? data.asOfUtc.value : this.asOfUtc,
      payloadJson: data.payloadJson.present
          ? data.payloadJson.value
          : this.payloadJson,
      cachedAtUtc: data.cachedAtUtc.present
          ? data.cachedAtUtc.value
          : this.cachedAtUtc,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PublicRoadGraph(')
          ..write('communityId: $communityId, ')
          ..write('mode: $mode, ')
          ..write('dataMode: $dataMode, ')
          ..write('graphVersion: $graphVersion, ')
          ..write('routingRevision: $routingRevision, ')
          ..write('sourceLabel: $sourceLabel, ')
          ..write('asOfUtc: $asOfUtc, ')
          ..write('payloadJson: $payloadJson, ')
          ..write('cachedAtUtc: $cachedAtUtc')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    communityId,
    mode,
    dataMode,
    graphVersion,
    routingRevision,
    sourceLabel,
    asOfUtc,
    payloadJson,
    cachedAtUtc,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PublicRoadGraph &&
          other.communityId == this.communityId &&
          other.mode == this.mode &&
          other.dataMode == this.dataMode &&
          other.graphVersion == this.graphVersion &&
          other.routingRevision == this.routingRevision &&
          other.sourceLabel == this.sourceLabel &&
          other.asOfUtc == this.asOfUtc &&
          other.payloadJson == this.payloadJson &&
          other.cachedAtUtc == this.cachedAtUtc);
}

class PublicRoadGraphsCompanion extends UpdateCompanion<PublicRoadGraph> {
  final Value<String> communityId;
  final Value<String> mode;
  final Value<String> dataMode;
  final Value<int> graphVersion;
  final Value<int> routingRevision;
  final Value<String> sourceLabel;
  final Value<DateTime> asOfUtc;
  final Value<String> payloadJson;
  final Value<DateTime> cachedAtUtc;
  final Value<int> rowid;
  const PublicRoadGraphsCompanion({
    this.communityId = const Value.absent(),
    this.mode = const Value.absent(),
    this.dataMode = const Value.absent(),
    this.graphVersion = const Value.absent(),
    this.routingRevision = const Value.absent(),
    this.sourceLabel = const Value.absent(),
    this.asOfUtc = const Value.absent(),
    this.payloadJson = const Value.absent(),
    this.cachedAtUtc = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PublicRoadGraphsCompanion.insert({
    required String communityId,
    required String mode,
    required String dataMode,
    required int graphVersion,
    required int routingRevision,
    required String sourceLabel,
    required DateTime asOfUtc,
    required String payloadJson,
    required DateTime cachedAtUtc,
    this.rowid = const Value.absent(),
  }) : communityId = Value(communityId),
       mode = Value(mode),
       dataMode = Value(dataMode),
       graphVersion = Value(graphVersion),
       routingRevision = Value(routingRevision),
       sourceLabel = Value(sourceLabel),
       asOfUtc = Value(asOfUtc),
       payloadJson = Value(payloadJson),
       cachedAtUtc = Value(cachedAtUtc);
  static Insertable<PublicRoadGraph> custom({
    Expression<String>? communityId,
    Expression<String>? mode,
    Expression<String>? dataMode,
    Expression<int>? graphVersion,
    Expression<int>? routingRevision,
    Expression<String>? sourceLabel,
    Expression<DateTime>? asOfUtc,
    Expression<String>? payloadJson,
    Expression<DateTime>? cachedAtUtc,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (communityId != null) 'community_id': communityId,
      if (mode != null) 'mode': mode,
      if (dataMode != null) 'data_mode': dataMode,
      if (graphVersion != null) 'graph_version': graphVersion,
      if (routingRevision != null) 'routing_revision': routingRevision,
      if (sourceLabel != null) 'source_label': sourceLabel,
      if (asOfUtc != null) 'as_of_utc': asOfUtc,
      if (payloadJson != null) 'payload_json': payloadJson,
      if (cachedAtUtc != null) 'cached_at_utc': cachedAtUtc,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PublicRoadGraphsCompanion copyWith({
    Value<String>? communityId,
    Value<String>? mode,
    Value<String>? dataMode,
    Value<int>? graphVersion,
    Value<int>? routingRevision,
    Value<String>? sourceLabel,
    Value<DateTime>? asOfUtc,
    Value<String>? payloadJson,
    Value<DateTime>? cachedAtUtc,
    Value<int>? rowid,
  }) {
    return PublicRoadGraphsCompanion(
      communityId: communityId ?? this.communityId,
      mode: mode ?? this.mode,
      dataMode: dataMode ?? this.dataMode,
      graphVersion: graphVersion ?? this.graphVersion,
      routingRevision: routingRevision ?? this.routingRevision,
      sourceLabel: sourceLabel ?? this.sourceLabel,
      asOfUtc: asOfUtc ?? this.asOfUtc,
      payloadJson: payloadJson ?? this.payloadJson,
      cachedAtUtc: cachedAtUtc ?? this.cachedAtUtc,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (communityId.present) {
      map['community_id'] = Variable<String>(communityId.value);
    }
    if (mode.present) {
      map['mode'] = Variable<String>(mode.value);
    }
    if (dataMode.present) {
      map['data_mode'] = Variable<String>(dataMode.value);
    }
    if (graphVersion.present) {
      map['graph_version'] = Variable<int>(graphVersion.value);
    }
    if (routingRevision.present) {
      map['routing_revision'] = Variable<int>(routingRevision.value);
    }
    if (sourceLabel.present) {
      map['source_label'] = Variable<String>(sourceLabel.value);
    }
    if (asOfUtc.present) {
      map['as_of_utc'] = Variable<DateTime>(asOfUtc.value);
    }
    if (payloadJson.present) {
      map['payload_json'] = Variable<String>(payloadJson.value);
    }
    if (cachedAtUtc.present) {
      map['cached_at_utc'] = Variable<DateTime>(cachedAtUtc.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PublicRoadGraphsCompanion(')
          ..write('communityId: $communityId, ')
          ..write('mode: $mode, ')
          ..write('dataMode: $dataMode, ')
          ..write('graphVersion: $graphVersion, ')
          ..write('routingRevision: $routingRevision, ')
          ..write('sourceLabel: $sourceLabel, ')
          ..write('asOfUtc: $asOfUtc, ')
          ..write('payloadJson: $payloadJson, ')
          ..write('cachedAtUtc: $cachedAtUtc, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $RoadReportDraftsTable extends RoadReportDrafts
    with TableInfo<$RoadReportDraftsTable, RoadReportDraft> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $RoadReportDraftsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _draftIdMeta = const VerificationMeta(
    'draftId',
  );
  @override
  late final GeneratedColumn<String> draftId = GeneratedColumn<String>(
    'draft_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _accountIdMeta = const VerificationMeta(
    'accountId',
  );
  @override
  late final GeneratedColumn<String> accountId = GeneratedColumn<String>(
    'account_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _communityIdMeta = const VerificationMeta(
    'communityId',
  );
  @override
  late final GeneratedColumn<String> communityId = GeneratedColumn<String>(
    'community_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _modeMeta = const VerificationMeta('mode');
  @override
  late final GeneratedColumn<String> mode = GeneratedColumn<String>(
    'mode',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _dataModeMeta = const VerificationMeta(
    'dataMode',
  );
  @override
  late final GeneratedColumn<String> dataMode = GeneratedColumn<String>(
    'data_mode',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _segmentIdMeta = const VerificationMeta(
    'segmentId',
  );
  @override
  late final GeneratedColumn<String> segmentId = GeneratedColumn<String>(
    'segment_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _segmentLabelMeta = const VerificationMeta(
    'segmentLabel',
  );
  @override
  late final GeneratedColumn<String> segmentLabel = GeneratedColumn<String>(
    'segment_label',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _categoryMeta = const VerificationMeta(
    'category',
  );
  @override
  late final GeneratedColumn<String> category = GeneratedColumn<String>(
    'category',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _directionMeta = const VerificationMeta(
    'direction',
  );
  @override
  late final GeneratedColumn<String> direction = GeneratedColumn<String>(
    'direction',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _profileMeta = const VerificationMeta(
    'profile',
  );
  @override
  late final GeneratedColumn<String> profile = GeneratedColumn<String>(
    'profile',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _noteMeta = const VerificationMeta('note');
  @override
  late final GeneratedColumn<String> note = GeneratedColumn<String>(
    'note',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _photoBase64Meta = const VerificationMeta(
    'photoBase64',
  );
  @override
  late final GeneratedColumn<String> photoBase64 = GeneratedColumn<String>(
    'photo_base64',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _graphVersionMeta = const VerificationMeta(
    'graphVersion',
  );
  @override
  late final GeneratedColumn<int> graphVersion = GeneratedColumn<int>(
    'graph_version',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _observedAtUtcMeta = const VerificationMeta(
    'observedAtUtc',
  );
  @override
  late final GeneratedColumn<DateTime> observedAtUtc =
      GeneratedColumn<DateTime>(
        'observed_at_utc',
        aliasedName,
        false,
        type: DriftSqlType.dateTime,
        requiredDuringInsert: true,
      );
  static const VerificationMeta _createdAtUtcMeta = const VerificationMeta(
    'createdAtUtc',
  );
  @override
  late final GeneratedColumn<DateTime> createdAtUtc = GeneratedColumn<DateTime>(
    'created_at_utc',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _lastErrorCodeMeta = const VerificationMeta(
    'lastErrorCode',
  );
  @override
  late final GeneratedColumn<String> lastErrorCode = GeneratedColumn<String>(
    'last_error_code',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    draftId,
    accountId,
    communityId,
    mode,
    dataMode,
    segmentId,
    segmentLabel,
    category,
    direction,
    profile,
    note,
    photoBase64,
    graphVersion,
    observedAtUtc,
    createdAtUtc,
    lastErrorCode,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'road_report_drafts';
  @override
  VerificationContext validateIntegrity(
    Insertable<RoadReportDraft> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('draft_id')) {
      context.handle(
        _draftIdMeta,
        draftId.isAcceptableOrUnknown(data['draft_id']!, _draftIdMeta),
      );
    } else if (isInserting) {
      context.missing(_draftIdMeta);
    }
    if (data.containsKey('account_id')) {
      context.handle(
        _accountIdMeta,
        accountId.isAcceptableOrUnknown(data['account_id']!, _accountIdMeta),
      );
    } else if (isInserting) {
      context.missing(_accountIdMeta);
    }
    if (data.containsKey('community_id')) {
      context.handle(
        _communityIdMeta,
        communityId.isAcceptableOrUnknown(
          data['community_id']!,
          _communityIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_communityIdMeta);
    }
    if (data.containsKey('mode')) {
      context.handle(
        _modeMeta,
        mode.isAcceptableOrUnknown(data['mode']!, _modeMeta),
      );
    } else if (isInserting) {
      context.missing(_modeMeta);
    }
    if (data.containsKey('data_mode')) {
      context.handle(
        _dataModeMeta,
        dataMode.isAcceptableOrUnknown(data['data_mode']!, _dataModeMeta),
      );
    } else if (isInserting) {
      context.missing(_dataModeMeta);
    }
    if (data.containsKey('segment_id')) {
      context.handle(
        _segmentIdMeta,
        segmentId.isAcceptableOrUnknown(data['segment_id']!, _segmentIdMeta),
      );
    } else if (isInserting) {
      context.missing(_segmentIdMeta);
    }
    if (data.containsKey('segment_label')) {
      context.handle(
        _segmentLabelMeta,
        segmentLabel.isAcceptableOrUnknown(
          data['segment_label']!,
          _segmentLabelMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_segmentLabelMeta);
    }
    if (data.containsKey('category')) {
      context.handle(
        _categoryMeta,
        category.isAcceptableOrUnknown(data['category']!, _categoryMeta),
      );
    } else if (isInserting) {
      context.missing(_categoryMeta);
    }
    if (data.containsKey('direction')) {
      context.handle(
        _directionMeta,
        direction.isAcceptableOrUnknown(data['direction']!, _directionMeta),
      );
    } else if (isInserting) {
      context.missing(_directionMeta);
    }
    if (data.containsKey('profile')) {
      context.handle(
        _profileMeta,
        profile.isAcceptableOrUnknown(data['profile']!, _profileMeta),
      );
    } else if (isInserting) {
      context.missing(_profileMeta);
    }
    if (data.containsKey('note')) {
      context.handle(
        _noteMeta,
        note.isAcceptableOrUnknown(data['note']!, _noteMeta),
      );
    }
    if (data.containsKey('photo_base64')) {
      context.handle(
        _photoBase64Meta,
        photoBase64.isAcceptableOrUnknown(
          data['photo_base64']!,
          _photoBase64Meta,
        ),
      );
    }
    if (data.containsKey('graph_version')) {
      context.handle(
        _graphVersionMeta,
        graphVersion.isAcceptableOrUnknown(
          data['graph_version']!,
          _graphVersionMeta,
        ),
      );
    }
    if (data.containsKey('observed_at_utc')) {
      context.handle(
        _observedAtUtcMeta,
        observedAtUtc.isAcceptableOrUnknown(
          data['observed_at_utc']!,
          _observedAtUtcMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_observedAtUtcMeta);
    }
    if (data.containsKey('created_at_utc')) {
      context.handle(
        _createdAtUtcMeta,
        createdAtUtc.isAcceptableOrUnknown(
          data['created_at_utc']!,
          _createdAtUtcMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_createdAtUtcMeta);
    }
    if (data.containsKey('last_error_code')) {
      context.handle(
        _lastErrorCodeMeta,
        lastErrorCode.isAcceptableOrUnknown(
          data['last_error_code']!,
          _lastErrorCodeMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {draftId};
  @override
  RoadReportDraft map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return RoadReportDraft(
      draftId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}draft_id'],
      )!,
      accountId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}account_id'],
      )!,
      communityId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}community_id'],
      )!,
      mode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mode'],
      )!,
      dataMode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}data_mode'],
      )!,
      segmentId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}segment_id'],
      )!,
      segmentLabel: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}segment_label'],
      )!,
      category: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}category'],
      )!,
      direction: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}direction'],
      )!,
      profile: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}profile'],
      )!,
      note: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}note'],
      ),
      photoBase64: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}photo_base64'],
      ),
      graphVersion: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}graph_version'],
      ),
      observedAtUtc: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}observed_at_utc'],
      )!,
      createdAtUtc: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at_utc'],
      )!,
      lastErrorCode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}last_error_code'],
      ),
    );
  }

  @override
  $RoadReportDraftsTable createAlias(String alias) {
    return $RoadReportDraftsTable(attachedDatabase, alias);
  }
}

class RoadReportDraft extends DataClass implements Insertable<RoadReportDraft> {
  final String draftId;
  final String accountId;
  final String communityId;
  final String mode;
  final String dataMode;
  final String segmentId;
  final String segmentLabel;
  final String category;
  final String direction;
  final String profile;
  final String? note;
  final String? photoBase64;
  final int? graphVersion;
  final DateTime observedAtUtc;
  final DateTime createdAtUtc;
  final String? lastErrorCode;
  const RoadReportDraft({
    required this.draftId,
    required this.accountId,
    required this.communityId,
    required this.mode,
    required this.dataMode,
    required this.segmentId,
    required this.segmentLabel,
    required this.category,
    required this.direction,
    required this.profile,
    this.note,
    this.photoBase64,
    this.graphVersion,
    required this.observedAtUtc,
    required this.createdAtUtc,
    this.lastErrorCode,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['draft_id'] = Variable<String>(draftId);
    map['account_id'] = Variable<String>(accountId);
    map['community_id'] = Variable<String>(communityId);
    map['mode'] = Variable<String>(mode);
    map['data_mode'] = Variable<String>(dataMode);
    map['segment_id'] = Variable<String>(segmentId);
    map['segment_label'] = Variable<String>(segmentLabel);
    map['category'] = Variable<String>(category);
    map['direction'] = Variable<String>(direction);
    map['profile'] = Variable<String>(profile);
    if (!nullToAbsent || note != null) {
      map['note'] = Variable<String>(note);
    }
    if (!nullToAbsent || photoBase64 != null) {
      map['photo_base64'] = Variable<String>(photoBase64);
    }
    if (!nullToAbsent || graphVersion != null) {
      map['graph_version'] = Variable<int>(graphVersion);
    }
    map['observed_at_utc'] = Variable<DateTime>(observedAtUtc);
    map['created_at_utc'] = Variable<DateTime>(createdAtUtc);
    if (!nullToAbsent || lastErrorCode != null) {
      map['last_error_code'] = Variable<String>(lastErrorCode);
    }
    return map;
  }

  RoadReportDraftsCompanion toCompanion(bool nullToAbsent) {
    return RoadReportDraftsCompanion(
      draftId: Value(draftId),
      accountId: Value(accountId),
      communityId: Value(communityId),
      mode: Value(mode),
      dataMode: Value(dataMode),
      segmentId: Value(segmentId),
      segmentLabel: Value(segmentLabel),
      category: Value(category),
      direction: Value(direction),
      profile: Value(profile),
      note: note == null && nullToAbsent ? const Value.absent() : Value(note),
      photoBase64: photoBase64 == null && nullToAbsent
          ? const Value.absent()
          : Value(photoBase64),
      graphVersion: graphVersion == null && nullToAbsent
          ? const Value.absent()
          : Value(graphVersion),
      observedAtUtc: Value(observedAtUtc),
      createdAtUtc: Value(createdAtUtc),
      lastErrorCode: lastErrorCode == null && nullToAbsent
          ? const Value.absent()
          : Value(lastErrorCode),
    );
  }

  factory RoadReportDraft.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return RoadReportDraft(
      draftId: serializer.fromJson<String>(json['draftId']),
      accountId: serializer.fromJson<String>(json['accountId']),
      communityId: serializer.fromJson<String>(json['communityId']),
      mode: serializer.fromJson<String>(json['mode']),
      dataMode: serializer.fromJson<String>(json['dataMode']),
      segmentId: serializer.fromJson<String>(json['segmentId']),
      segmentLabel: serializer.fromJson<String>(json['segmentLabel']),
      category: serializer.fromJson<String>(json['category']),
      direction: serializer.fromJson<String>(json['direction']),
      profile: serializer.fromJson<String>(json['profile']),
      note: serializer.fromJson<String?>(json['note']),
      photoBase64: serializer.fromJson<String?>(json['photoBase64']),
      graphVersion: serializer.fromJson<int?>(json['graphVersion']),
      observedAtUtc: serializer.fromJson<DateTime>(json['observedAtUtc']),
      createdAtUtc: serializer.fromJson<DateTime>(json['createdAtUtc']),
      lastErrorCode: serializer.fromJson<String?>(json['lastErrorCode']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'draftId': serializer.toJson<String>(draftId),
      'accountId': serializer.toJson<String>(accountId),
      'communityId': serializer.toJson<String>(communityId),
      'mode': serializer.toJson<String>(mode),
      'dataMode': serializer.toJson<String>(dataMode),
      'segmentId': serializer.toJson<String>(segmentId),
      'segmentLabel': serializer.toJson<String>(segmentLabel),
      'category': serializer.toJson<String>(category),
      'direction': serializer.toJson<String>(direction),
      'profile': serializer.toJson<String>(profile),
      'note': serializer.toJson<String?>(note),
      'photoBase64': serializer.toJson<String?>(photoBase64),
      'graphVersion': serializer.toJson<int?>(graphVersion),
      'observedAtUtc': serializer.toJson<DateTime>(observedAtUtc),
      'createdAtUtc': serializer.toJson<DateTime>(createdAtUtc),
      'lastErrorCode': serializer.toJson<String?>(lastErrorCode),
    };
  }

  RoadReportDraft copyWith({
    String? draftId,
    String? accountId,
    String? communityId,
    String? mode,
    String? dataMode,
    String? segmentId,
    String? segmentLabel,
    String? category,
    String? direction,
    String? profile,
    Value<String?> note = const Value.absent(),
    Value<String?> photoBase64 = const Value.absent(),
    Value<int?> graphVersion = const Value.absent(),
    DateTime? observedAtUtc,
    DateTime? createdAtUtc,
    Value<String?> lastErrorCode = const Value.absent(),
  }) => RoadReportDraft(
    draftId: draftId ?? this.draftId,
    accountId: accountId ?? this.accountId,
    communityId: communityId ?? this.communityId,
    mode: mode ?? this.mode,
    dataMode: dataMode ?? this.dataMode,
    segmentId: segmentId ?? this.segmentId,
    segmentLabel: segmentLabel ?? this.segmentLabel,
    category: category ?? this.category,
    direction: direction ?? this.direction,
    profile: profile ?? this.profile,
    note: note.present ? note.value : this.note,
    photoBase64: photoBase64.present ? photoBase64.value : this.photoBase64,
    graphVersion: graphVersion.present ? graphVersion.value : this.graphVersion,
    observedAtUtc: observedAtUtc ?? this.observedAtUtc,
    createdAtUtc: createdAtUtc ?? this.createdAtUtc,
    lastErrorCode: lastErrorCode.present
        ? lastErrorCode.value
        : this.lastErrorCode,
  );
  RoadReportDraft copyWithCompanion(RoadReportDraftsCompanion data) {
    return RoadReportDraft(
      draftId: data.draftId.present ? data.draftId.value : this.draftId,
      accountId: data.accountId.present ? data.accountId.value : this.accountId,
      communityId: data.communityId.present
          ? data.communityId.value
          : this.communityId,
      mode: data.mode.present ? data.mode.value : this.mode,
      dataMode: data.dataMode.present ? data.dataMode.value : this.dataMode,
      segmentId: data.segmentId.present ? data.segmentId.value : this.segmentId,
      segmentLabel: data.segmentLabel.present
          ? data.segmentLabel.value
          : this.segmentLabel,
      category: data.category.present ? data.category.value : this.category,
      direction: data.direction.present ? data.direction.value : this.direction,
      profile: data.profile.present ? data.profile.value : this.profile,
      note: data.note.present ? data.note.value : this.note,
      photoBase64: data.photoBase64.present
          ? data.photoBase64.value
          : this.photoBase64,
      graphVersion: data.graphVersion.present
          ? data.graphVersion.value
          : this.graphVersion,
      observedAtUtc: data.observedAtUtc.present
          ? data.observedAtUtc.value
          : this.observedAtUtc,
      createdAtUtc: data.createdAtUtc.present
          ? data.createdAtUtc.value
          : this.createdAtUtc,
      lastErrorCode: data.lastErrorCode.present
          ? data.lastErrorCode.value
          : this.lastErrorCode,
    );
  }

  @override
  String toString() {
    return (StringBuffer('RoadReportDraft(')
          ..write('draftId: $draftId, ')
          ..write('accountId: $accountId, ')
          ..write('communityId: $communityId, ')
          ..write('mode: $mode, ')
          ..write('dataMode: $dataMode, ')
          ..write('segmentId: $segmentId, ')
          ..write('segmentLabel: $segmentLabel, ')
          ..write('category: $category, ')
          ..write('direction: $direction, ')
          ..write('profile: $profile, ')
          ..write('note: $note, ')
          ..write('photoBase64: $photoBase64, ')
          ..write('graphVersion: $graphVersion, ')
          ..write('observedAtUtc: $observedAtUtc, ')
          ..write('createdAtUtc: $createdAtUtc, ')
          ..write('lastErrorCode: $lastErrorCode')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    draftId,
    accountId,
    communityId,
    mode,
    dataMode,
    segmentId,
    segmentLabel,
    category,
    direction,
    profile,
    note,
    photoBase64,
    graphVersion,
    observedAtUtc,
    createdAtUtc,
    lastErrorCode,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is RoadReportDraft &&
          other.draftId == this.draftId &&
          other.accountId == this.accountId &&
          other.communityId == this.communityId &&
          other.mode == this.mode &&
          other.dataMode == this.dataMode &&
          other.segmentId == this.segmentId &&
          other.segmentLabel == this.segmentLabel &&
          other.category == this.category &&
          other.direction == this.direction &&
          other.profile == this.profile &&
          other.note == this.note &&
          other.photoBase64 == this.photoBase64 &&
          other.graphVersion == this.graphVersion &&
          other.observedAtUtc == this.observedAtUtc &&
          other.createdAtUtc == this.createdAtUtc &&
          other.lastErrorCode == this.lastErrorCode);
}

class RoadReportDraftsCompanion extends UpdateCompanion<RoadReportDraft> {
  final Value<String> draftId;
  final Value<String> accountId;
  final Value<String> communityId;
  final Value<String> mode;
  final Value<String> dataMode;
  final Value<String> segmentId;
  final Value<String> segmentLabel;
  final Value<String> category;
  final Value<String> direction;
  final Value<String> profile;
  final Value<String?> note;
  final Value<String?> photoBase64;
  final Value<int?> graphVersion;
  final Value<DateTime> observedAtUtc;
  final Value<DateTime> createdAtUtc;
  final Value<String?> lastErrorCode;
  final Value<int> rowid;
  const RoadReportDraftsCompanion({
    this.draftId = const Value.absent(),
    this.accountId = const Value.absent(),
    this.communityId = const Value.absent(),
    this.mode = const Value.absent(),
    this.dataMode = const Value.absent(),
    this.segmentId = const Value.absent(),
    this.segmentLabel = const Value.absent(),
    this.category = const Value.absent(),
    this.direction = const Value.absent(),
    this.profile = const Value.absent(),
    this.note = const Value.absent(),
    this.photoBase64 = const Value.absent(),
    this.graphVersion = const Value.absent(),
    this.observedAtUtc = const Value.absent(),
    this.createdAtUtc = const Value.absent(),
    this.lastErrorCode = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  RoadReportDraftsCompanion.insert({
    required String draftId,
    required String accountId,
    required String communityId,
    required String mode,
    required String dataMode,
    required String segmentId,
    required String segmentLabel,
    required String category,
    required String direction,
    required String profile,
    this.note = const Value.absent(),
    this.photoBase64 = const Value.absent(),
    this.graphVersion = const Value.absent(),
    required DateTime observedAtUtc,
    required DateTime createdAtUtc,
    this.lastErrorCode = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : draftId = Value(draftId),
       accountId = Value(accountId),
       communityId = Value(communityId),
       mode = Value(mode),
       dataMode = Value(dataMode),
       segmentId = Value(segmentId),
       segmentLabel = Value(segmentLabel),
       category = Value(category),
       direction = Value(direction),
       profile = Value(profile),
       observedAtUtc = Value(observedAtUtc),
       createdAtUtc = Value(createdAtUtc);
  static Insertable<RoadReportDraft> custom({
    Expression<String>? draftId,
    Expression<String>? accountId,
    Expression<String>? communityId,
    Expression<String>? mode,
    Expression<String>? dataMode,
    Expression<String>? segmentId,
    Expression<String>? segmentLabel,
    Expression<String>? category,
    Expression<String>? direction,
    Expression<String>? profile,
    Expression<String>? note,
    Expression<String>? photoBase64,
    Expression<int>? graphVersion,
    Expression<DateTime>? observedAtUtc,
    Expression<DateTime>? createdAtUtc,
    Expression<String>? lastErrorCode,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (draftId != null) 'draft_id': draftId,
      if (accountId != null) 'account_id': accountId,
      if (communityId != null) 'community_id': communityId,
      if (mode != null) 'mode': mode,
      if (dataMode != null) 'data_mode': dataMode,
      if (segmentId != null) 'segment_id': segmentId,
      if (segmentLabel != null) 'segment_label': segmentLabel,
      if (category != null) 'category': category,
      if (direction != null) 'direction': direction,
      if (profile != null) 'profile': profile,
      if (note != null) 'note': note,
      if (photoBase64 != null) 'photo_base64': photoBase64,
      if (graphVersion != null) 'graph_version': graphVersion,
      if (observedAtUtc != null) 'observed_at_utc': observedAtUtc,
      if (createdAtUtc != null) 'created_at_utc': createdAtUtc,
      if (lastErrorCode != null) 'last_error_code': lastErrorCode,
      if (rowid != null) 'rowid': rowid,
    });
  }

  RoadReportDraftsCompanion copyWith({
    Value<String>? draftId,
    Value<String>? accountId,
    Value<String>? communityId,
    Value<String>? mode,
    Value<String>? dataMode,
    Value<String>? segmentId,
    Value<String>? segmentLabel,
    Value<String>? category,
    Value<String>? direction,
    Value<String>? profile,
    Value<String?>? note,
    Value<String?>? photoBase64,
    Value<int?>? graphVersion,
    Value<DateTime>? observedAtUtc,
    Value<DateTime>? createdAtUtc,
    Value<String?>? lastErrorCode,
    Value<int>? rowid,
  }) {
    return RoadReportDraftsCompanion(
      draftId: draftId ?? this.draftId,
      accountId: accountId ?? this.accountId,
      communityId: communityId ?? this.communityId,
      mode: mode ?? this.mode,
      dataMode: dataMode ?? this.dataMode,
      segmentId: segmentId ?? this.segmentId,
      segmentLabel: segmentLabel ?? this.segmentLabel,
      category: category ?? this.category,
      direction: direction ?? this.direction,
      profile: profile ?? this.profile,
      note: note ?? this.note,
      photoBase64: photoBase64 ?? this.photoBase64,
      graphVersion: graphVersion ?? this.graphVersion,
      observedAtUtc: observedAtUtc ?? this.observedAtUtc,
      createdAtUtc: createdAtUtc ?? this.createdAtUtc,
      lastErrorCode: lastErrorCode ?? this.lastErrorCode,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (draftId.present) {
      map['draft_id'] = Variable<String>(draftId.value);
    }
    if (accountId.present) {
      map['account_id'] = Variable<String>(accountId.value);
    }
    if (communityId.present) {
      map['community_id'] = Variable<String>(communityId.value);
    }
    if (mode.present) {
      map['mode'] = Variable<String>(mode.value);
    }
    if (dataMode.present) {
      map['data_mode'] = Variable<String>(dataMode.value);
    }
    if (segmentId.present) {
      map['segment_id'] = Variable<String>(segmentId.value);
    }
    if (segmentLabel.present) {
      map['segment_label'] = Variable<String>(segmentLabel.value);
    }
    if (category.present) {
      map['category'] = Variable<String>(category.value);
    }
    if (direction.present) {
      map['direction'] = Variable<String>(direction.value);
    }
    if (profile.present) {
      map['profile'] = Variable<String>(profile.value);
    }
    if (note.present) {
      map['note'] = Variable<String>(note.value);
    }
    if (photoBase64.present) {
      map['photo_base64'] = Variable<String>(photoBase64.value);
    }
    if (graphVersion.present) {
      map['graph_version'] = Variable<int>(graphVersion.value);
    }
    if (observedAtUtc.present) {
      map['observed_at_utc'] = Variable<DateTime>(observedAtUtc.value);
    }
    if (createdAtUtc.present) {
      map['created_at_utc'] = Variable<DateTime>(createdAtUtc.value);
    }
    if (lastErrorCode.present) {
      map['last_error_code'] = Variable<String>(lastErrorCode.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('RoadReportDraftsCompanion(')
          ..write('draftId: $draftId, ')
          ..write('accountId: $accountId, ')
          ..write('communityId: $communityId, ')
          ..write('mode: $mode, ')
          ..write('dataMode: $dataMode, ')
          ..write('segmentId: $segmentId, ')
          ..write('segmentLabel: $segmentLabel, ')
          ..write('category: $category, ')
          ..write('direction: $direction, ')
          ..write('profile: $profile, ')
          ..write('note: $note, ')
          ..write('photoBase64: $photoBase64, ')
          ..write('graphVersion: $graphVersion, ')
          ..write('observedAtUtc: $observedAtUtc, ')
          ..write('createdAtUtc: $createdAtUtc, ')
          ..write('lastErrorCode: $lastErrorCode, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$JagaDatabase extends GeneratedDatabase {
  _$JagaDatabase(QueryExecutor e) : super(e);
  $JagaDatabaseManager get managers => $JagaDatabaseManager(this);
  late final $PublicVolcanoesTable publicVolcanoes = $PublicVolcanoesTable(
    this,
  );
  late final $PublicReportsTable publicReports = $PublicReportsTable(this);
  late final $PublicGuidesTable publicGuides = $PublicGuidesTable(this);
  late final $PublicSitesTable publicSites = $PublicSitesTable(this);
  late final $SessionMetasTable sessionMetas = $SessionMetasTable(this);
  late final $ScopedCyclesTable scopedCycles = $ScopedCyclesTable(this);
  late final $ScopedOperationsTable scopedOperations = $ScopedOperationsTable(
    this,
  );
  late final $ScopedHouseholdsTable scopedHouseholds = $ScopedHouseholdsTable(
    this,
  );
  late final $ScopedResidentsTable scopedResidents = $ScopedResidentsTable(
    this,
  );
  late final $ScopedTasksTable scopedTasks = $ScopedTasksTable(this);
  late final $ScopedHelpRequestsTable scopedHelpRequests =
      $ScopedHelpRequestsTable(this);
  late final $OutboxEventsTable outboxEvents = $OutboxEventsTable(this);
  late final $EventReceiptsTable eventReceipts = $EventReceiptsTable(this);
  late final $LocalOverlaysTable localOverlays = $LocalOverlaysTable(this);
  late final $TrustRostersTable trustRosters = $TrustRostersTable(this);
  late final $SyncMetasTable syncMetas = $SyncMetasTable(this);
  late final $ScopedSyncSnapshotsTable scopedSyncSnapshots =
      $ScopedSyncSnapshotsTable(this);
  late final $InboxItemsTable inboxItems = $InboxItemsTable(this);
  late final $PublicRoadGraphsTable publicRoadGraphs = $PublicRoadGraphsTable(
    this,
  );
  late final $RoadReportDraftsTable roadReportDrafts = $RoadReportDraftsTable(
    this,
  );
  late final OutboxDao outboxDao = OutboxDao(this as JagaDatabase);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    publicVolcanoes,
    publicReports,
    publicGuides,
    publicSites,
    sessionMetas,
    scopedCycles,
    scopedOperations,
    scopedHouseholds,
    scopedResidents,
    scopedTasks,
    scopedHelpRequests,
    outboxEvents,
    eventReceipts,
    localOverlays,
    trustRosters,
    syncMetas,
    scopedSyncSnapshots,
    inboxItems,
    publicRoadGraphs,
    roadReportDrafts,
  ];
}

typedef $$PublicVolcanoesTableCreateCompanionBuilder =
    PublicVolcanoesCompanion Function({
      required String id,
      required String sourceKey,
      required String name,
      required String dataMode,
      Value<bool> coordsVerified,
      Value<double?> latitude,
      Value<double?> longitude,
      Value<String?> latestLevelRaw,
      Value<DateTime?> activitySinceUtc,
      Value<DateTime?> activityCheckedAtUtc,
      Value<DateTime?> activityValidUntilUtc,
      required DateTime cachedAtUtc,
      Value<int> rowid,
    });
typedef $$PublicVolcanoesTableUpdateCompanionBuilder =
    PublicVolcanoesCompanion Function({
      Value<String> id,
      Value<String> sourceKey,
      Value<String> name,
      Value<String> dataMode,
      Value<bool> coordsVerified,
      Value<double?> latitude,
      Value<double?> longitude,
      Value<String?> latestLevelRaw,
      Value<DateTime?> activitySinceUtc,
      Value<DateTime?> activityCheckedAtUtc,
      Value<DateTime?> activityValidUntilUtc,
      Value<DateTime> cachedAtUtc,
      Value<int> rowid,
    });

class $$PublicVolcanoesTableFilterComposer
    extends Composer<_$JagaDatabase, $PublicVolcanoesTable> {
  $$PublicVolcanoesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sourceKey => $composableBuilder(
    column: $table.sourceKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get dataMode => $composableBuilder(
    column: $table.dataMode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get coordsVerified => $composableBuilder(
    column: $table.coordsVerified,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get latitude => $composableBuilder(
    column: $table.latitude,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get longitude => $composableBuilder(
    column: $table.longitude,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get latestLevelRaw => $composableBuilder(
    column: $table.latestLevelRaw,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get activitySinceUtc => $composableBuilder(
    column: $table.activitySinceUtc,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get activityCheckedAtUtc => $composableBuilder(
    column: $table.activityCheckedAtUtc,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get activityValidUntilUtc => $composableBuilder(
    column: $table.activityValidUntilUtc,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get cachedAtUtc => $composableBuilder(
    column: $table.cachedAtUtc,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PublicVolcanoesTableOrderingComposer
    extends Composer<_$JagaDatabase, $PublicVolcanoesTable> {
  $$PublicVolcanoesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sourceKey => $composableBuilder(
    column: $table.sourceKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get dataMode => $composableBuilder(
    column: $table.dataMode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get coordsVerified => $composableBuilder(
    column: $table.coordsVerified,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get latitude => $composableBuilder(
    column: $table.latitude,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get longitude => $composableBuilder(
    column: $table.longitude,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get latestLevelRaw => $composableBuilder(
    column: $table.latestLevelRaw,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get activitySinceUtc => $composableBuilder(
    column: $table.activitySinceUtc,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get activityCheckedAtUtc => $composableBuilder(
    column: $table.activityCheckedAtUtc,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get activityValidUntilUtc => $composableBuilder(
    column: $table.activityValidUntilUtc,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get cachedAtUtc => $composableBuilder(
    column: $table.cachedAtUtc,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PublicVolcanoesTableAnnotationComposer
    extends Composer<_$JagaDatabase, $PublicVolcanoesTable> {
  $$PublicVolcanoesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get sourceKey =>
      $composableBuilder(column: $table.sourceKey, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get dataMode =>
      $composableBuilder(column: $table.dataMode, builder: (column) => column);

  GeneratedColumn<bool> get coordsVerified => $composableBuilder(
    column: $table.coordsVerified,
    builder: (column) => column,
  );

  GeneratedColumn<double> get latitude =>
      $composableBuilder(column: $table.latitude, builder: (column) => column);

  GeneratedColumn<double> get longitude =>
      $composableBuilder(column: $table.longitude, builder: (column) => column);

  GeneratedColumn<String> get latestLevelRaw => $composableBuilder(
    column: $table.latestLevelRaw,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get activitySinceUtc => $composableBuilder(
    column: $table.activitySinceUtc,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get activityCheckedAtUtc => $composableBuilder(
    column: $table.activityCheckedAtUtc,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get activityValidUntilUtc => $composableBuilder(
    column: $table.activityValidUntilUtc,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get cachedAtUtc => $composableBuilder(
    column: $table.cachedAtUtc,
    builder: (column) => column,
  );
}

class $$PublicVolcanoesTableTableManager
    extends
        RootTableManager<
          _$JagaDatabase,
          $PublicVolcanoesTable,
          PublicVolcanoRow,
          $$PublicVolcanoesTableFilterComposer,
          $$PublicVolcanoesTableOrderingComposer,
          $$PublicVolcanoesTableAnnotationComposer,
          $$PublicVolcanoesTableCreateCompanionBuilder,
          $$PublicVolcanoesTableUpdateCompanionBuilder,
          (
            PublicVolcanoRow,
            BaseReferences<
              _$JagaDatabase,
              $PublicVolcanoesTable,
              PublicVolcanoRow
            >,
          ),
          PublicVolcanoRow,
          PrefetchHooks Function()
        > {
  $$PublicVolcanoesTableTableManager(
    _$JagaDatabase db,
    $PublicVolcanoesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PublicVolcanoesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PublicVolcanoesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PublicVolcanoesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> sourceKey = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String> dataMode = const Value.absent(),
                Value<bool> coordsVerified = const Value.absent(),
                Value<double?> latitude = const Value.absent(),
                Value<double?> longitude = const Value.absent(),
                Value<String?> latestLevelRaw = const Value.absent(),
                Value<DateTime?> activitySinceUtc = const Value.absent(),
                Value<DateTime?> activityCheckedAtUtc = const Value.absent(),
                Value<DateTime?> activityValidUntilUtc = const Value.absent(),
                Value<DateTime> cachedAtUtc = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PublicVolcanoesCompanion(
                id: id,
                sourceKey: sourceKey,
                name: name,
                dataMode: dataMode,
                coordsVerified: coordsVerified,
                latitude: latitude,
                longitude: longitude,
                latestLevelRaw: latestLevelRaw,
                activitySinceUtc: activitySinceUtc,
                activityCheckedAtUtc: activityCheckedAtUtc,
                activityValidUntilUtc: activityValidUntilUtc,
                cachedAtUtc: cachedAtUtc,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String sourceKey,
                required String name,
                required String dataMode,
                Value<bool> coordsVerified = const Value.absent(),
                Value<double?> latitude = const Value.absent(),
                Value<double?> longitude = const Value.absent(),
                Value<String?> latestLevelRaw = const Value.absent(),
                Value<DateTime?> activitySinceUtc = const Value.absent(),
                Value<DateTime?> activityCheckedAtUtc = const Value.absent(),
                Value<DateTime?> activityValidUntilUtc = const Value.absent(),
                required DateTime cachedAtUtc,
                Value<int> rowid = const Value.absent(),
              }) => PublicVolcanoesCompanion.insert(
                id: id,
                sourceKey: sourceKey,
                name: name,
                dataMode: dataMode,
                coordsVerified: coordsVerified,
                latitude: latitude,
                longitude: longitude,
                latestLevelRaw: latestLevelRaw,
                activitySinceUtc: activitySinceUtc,
                activityCheckedAtUtc: activityCheckedAtUtc,
                activityValidUntilUtc: activityValidUntilUtc,
                cachedAtUtc: cachedAtUtc,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PublicVolcanoesTable, PublicVolcanoRow>(table),
                  BaseReferences<
                    _$JagaDatabase,
                    $PublicVolcanoesTable,
                    PublicVolcanoRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$PublicVolcanoesTableProcessedTableManager =
    ProcessedTableManager<
      _$JagaDatabase,
      $PublicVolcanoesTable,
      PublicVolcanoRow,
      $$PublicVolcanoesTableFilterComposer,
      $$PublicVolcanoesTableOrderingComposer,
      $$PublicVolcanoesTableAnnotationComposer,
      $$PublicVolcanoesTableCreateCompanionBuilder,
      $$PublicVolcanoesTableUpdateCompanionBuilder,
      (
        PublicVolcanoRow,
        BaseReferences<_$JagaDatabase, $PublicVolcanoesTable, PublicVolcanoRow>,
      ),
      PublicVolcanoRow,
      PrefetchHooks Function()
    >;
typedef $$PublicReportsTableCreateCompanionBuilder =
    PublicReportsCompanion Function({
      required String id,
      required String volcanoId,
      required String volcanoName,
      required int versionSeq,
      Value<String?> title,
      Value<String?> levelRaw,
      Value<String?> recommendationRaw,
      Value<String?> visualObservation,
      Value<String?> seismicObservationsJson,
      required String sourceLabel,
      required String freshness,
      Value<bool> isCurrent,
      required String dataMode,
      Value<DateTime?> issuedAtUtc,
      Value<DateTime?> updatedAtUtc,
      Value<DateTime?> fetchedAtUtc,
      Value<String?> officialUrl,
      Value<int> rowid,
    });
typedef $$PublicReportsTableUpdateCompanionBuilder =
    PublicReportsCompanion Function({
      Value<String> id,
      Value<String> volcanoId,
      Value<String> volcanoName,
      Value<int> versionSeq,
      Value<String?> title,
      Value<String?> levelRaw,
      Value<String?> recommendationRaw,
      Value<String?> visualObservation,
      Value<String?> seismicObservationsJson,
      Value<String> sourceLabel,
      Value<String> freshness,
      Value<bool> isCurrent,
      Value<String> dataMode,
      Value<DateTime?> issuedAtUtc,
      Value<DateTime?> updatedAtUtc,
      Value<DateTime?> fetchedAtUtc,
      Value<String?> officialUrl,
      Value<int> rowid,
    });

class $$PublicReportsTableFilterComposer
    extends Composer<_$JagaDatabase, $PublicReportsTable> {
  $$PublicReportsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get volcanoId => $composableBuilder(
    column: $table.volcanoId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get volcanoName => $composableBuilder(
    column: $table.volcanoName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get versionSeq => $composableBuilder(
    column: $table.versionSeq,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get levelRaw => $composableBuilder(
    column: $table.levelRaw,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get recommendationRaw => $composableBuilder(
    column: $table.recommendationRaw,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get visualObservation => $composableBuilder(
    column: $table.visualObservation,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get seismicObservationsJson => $composableBuilder(
    column: $table.seismicObservationsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sourceLabel => $composableBuilder(
    column: $table.sourceLabel,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get freshness => $composableBuilder(
    column: $table.freshness,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isCurrent => $composableBuilder(
    column: $table.isCurrent,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get dataMode => $composableBuilder(
    column: $table.dataMode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get issuedAtUtc => $composableBuilder(
    column: $table.issuedAtUtc,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAtUtc => $composableBuilder(
    column: $table.updatedAtUtc,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get fetchedAtUtc => $composableBuilder(
    column: $table.fetchedAtUtc,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get officialUrl => $composableBuilder(
    column: $table.officialUrl,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PublicReportsTableOrderingComposer
    extends Composer<_$JagaDatabase, $PublicReportsTable> {
  $$PublicReportsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get volcanoId => $composableBuilder(
    column: $table.volcanoId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get volcanoName => $composableBuilder(
    column: $table.volcanoName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get versionSeq => $composableBuilder(
    column: $table.versionSeq,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get levelRaw => $composableBuilder(
    column: $table.levelRaw,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get recommendationRaw => $composableBuilder(
    column: $table.recommendationRaw,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get visualObservation => $composableBuilder(
    column: $table.visualObservation,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get seismicObservationsJson => $composableBuilder(
    column: $table.seismicObservationsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sourceLabel => $composableBuilder(
    column: $table.sourceLabel,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get freshness => $composableBuilder(
    column: $table.freshness,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isCurrent => $composableBuilder(
    column: $table.isCurrent,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get dataMode => $composableBuilder(
    column: $table.dataMode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get issuedAtUtc => $composableBuilder(
    column: $table.issuedAtUtc,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAtUtc => $composableBuilder(
    column: $table.updatedAtUtc,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get fetchedAtUtc => $composableBuilder(
    column: $table.fetchedAtUtc,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get officialUrl => $composableBuilder(
    column: $table.officialUrl,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PublicReportsTableAnnotationComposer
    extends Composer<_$JagaDatabase, $PublicReportsTable> {
  $$PublicReportsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get volcanoId =>
      $composableBuilder(column: $table.volcanoId, builder: (column) => column);

  GeneratedColumn<String> get volcanoName => $composableBuilder(
    column: $table.volcanoName,
    builder: (column) => column,
  );

  GeneratedColumn<int> get versionSeq => $composableBuilder(
    column: $table.versionSeq,
    builder: (column) => column,
  );

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get levelRaw =>
      $composableBuilder(column: $table.levelRaw, builder: (column) => column);

  GeneratedColumn<String> get recommendationRaw => $composableBuilder(
    column: $table.recommendationRaw,
    builder: (column) => column,
  );

  GeneratedColumn<String> get visualObservation => $composableBuilder(
    column: $table.visualObservation,
    builder: (column) => column,
  );

  GeneratedColumn<String> get seismicObservationsJson => $composableBuilder(
    column: $table.seismicObservationsJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get sourceLabel => $composableBuilder(
    column: $table.sourceLabel,
    builder: (column) => column,
  );

  GeneratedColumn<String> get freshness =>
      $composableBuilder(column: $table.freshness, builder: (column) => column);

  GeneratedColumn<bool> get isCurrent =>
      $composableBuilder(column: $table.isCurrent, builder: (column) => column);

  GeneratedColumn<String> get dataMode =>
      $composableBuilder(column: $table.dataMode, builder: (column) => column);

  GeneratedColumn<DateTime> get issuedAtUtc => $composableBuilder(
    column: $table.issuedAtUtc,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get updatedAtUtc => $composableBuilder(
    column: $table.updatedAtUtc,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get fetchedAtUtc => $composableBuilder(
    column: $table.fetchedAtUtc,
    builder: (column) => column,
  );

  GeneratedColumn<String> get officialUrl => $composableBuilder(
    column: $table.officialUrl,
    builder: (column) => column,
  );
}

class $$PublicReportsTableTableManager
    extends
        RootTableManager<
          _$JagaDatabase,
          $PublicReportsTable,
          PublicReport,
          $$PublicReportsTableFilterComposer,
          $$PublicReportsTableOrderingComposer,
          $$PublicReportsTableAnnotationComposer,
          $$PublicReportsTableCreateCompanionBuilder,
          $$PublicReportsTableUpdateCompanionBuilder,
          (
            PublicReport,
            BaseReferences<_$JagaDatabase, $PublicReportsTable, PublicReport>,
          ),
          PublicReport,
          PrefetchHooks Function()
        > {
  $$PublicReportsTableTableManager(_$JagaDatabase db, $PublicReportsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PublicReportsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PublicReportsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PublicReportsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> volcanoId = const Value.absent(),
                Value<String> volcanoName = const Value.absent(),
                Value<int> versionSeq = const Value.absent(),
                Value<String?> title = const Value.absent(),
                Value<String?> levelRaw = const Value.absent(),
                Value<String?> recommendationRaw = const Value.absent(),
                Value<String?> visualObservation = const Value.absent(),
                Value<String?> seismicObservationsJson = const Value.absent(),
                Value<String> sourceLabel = const Value.absent(),
                Value<String> freshness = const Value.absent(),
                Value<bool> isCurrent = const Value.absent(),
                Value<String> dataMode = const Value.absent(),
                Value<DateTime?> issuedAtUtc = const Value.absent(),
                Value<DateTime?> updatedAtUtc = const Value.absent(),
                Value<DateTime?> fetchedAtUtc = const Value.absent(),
                Value<String?> officialUrl = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PublicReportsCompanion(
                id: id,
                volcanoId: volcanoId,
                volcanoName: volcanoName,
                versionSeq: versionSeq,
                title: title,
                levelRaw: levelRaw,
                recommendationRaw: recommendationRaw,
                visualObservation: visualObservation,
                seismicObservationsJson: seismicObservationsJson,
                sourceLabel: sourceLabel,
                freshness: freshness,
                isCurrent: isCurrent,
                dataMode: dataMode,
                issuedAtUtc: issuedAtUtc,
                updatedAtUtc: updatedAtUtc,
                fetchedAtUtc: fetchedAtUtc,
                officialUrl: officialUrl,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String volcanoId,
                required String volcanoName,
                required int versionSeq,
                Value<String?> title = const Value.absent(),
                Value<String?> levelRaw = const Value.absent(),
                Value<String?> recommendationRaw = const Value.absent(),
                Value<String?> visualObservation = const Value.absent(),
                Value<String?> seismicObservationsJson = const Value.absent(),
                required String sourceLabel,
                required String freshness,
                Value<bool> isCurrent = const Value.absent(),
                required String dataMode,
                Value<DateTime?> issuedAtUtc = const Value.absent(),
                Value<DateTime?> updatedAtUtc = const Value.absent(),
                Value<DateTime?> fetchedAtUtc = const Value.absent(),
                Value<String?> officialUrl = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PublicReportsCompanion.insert(
                id: id,
                volcanoId: volcanoId,
                volcanoName: volcanoName,
                versionSeq: versionSeq,
                title: title,
                levelRaw: levelRaw,
                recommendationRaw: recommendationRaw,
                visualObservation: visualObservation,
                seismicObservationsJson: seismicObservationsJson,
                sourceLabel: sourceLabel,
                freshness: freshness,
                isCurrent: isCurrent,
                dataMode: dataMode,
                issuedAtUtc: issuedAtUtc,
                updatedAtUtc: updatedAtUtc,
                fetchedAtUtc: fetchedAtUtc,
                officialUrl: officialUrl,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PublicReportsTable, PublicReport>(table),
                  BaseReferences<
                    _$JagaDatabase,
                    $PublicReportsTable,
                    PublicReport
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$PublicReportsTableProcessedTableManager =
    ProcessedTableManager<
      _$JagaDatabase,
      $PublicReportsTable,
      PublicReport,
      $$PublicReportsTableFilterComposer,
      $$PublicReportsTableOrderingComposer,
      $$PublicReportsTableAnnotationComposer,
      $$PublicReportsTableCreateCompanionBuilder,
      $$PublicReportsTableUpdateCompanionBuilder,
      (
        PublicReport,
        BaseReferences<_$JagaDatabase, $PublicReportsTable, PublicReport>,
      ),
      PublicReport,
      PrefetchHooks Function()
    >;
typedef $$PublicGuidesTableCreateCompanionBuilder =
    PublicGuidesCompanion Function({
      required String id,
      required String title,
      required String summary,
      required String body,
      required String sourceLabel,
      required DateTime verifiedAtUtc,
      required String dataMode,
      Value<String?> publicContactPhone,
      Value<int> rowid,
    });
typedef $$PublicGuidesTableUpdateCompanionBuilder =
    PublicGuidesCompanion Function({
      Value<String> id,
      Value<String> title,
      Value<String> summary,
      Value<String> body,
      Value<String> sourceLabel,
      Value<DateTime> verifiedAtUtc,
      Value<String> dataMode,
      Value<String?> publicContactPhone,
      Value<int> rowid,
    });

class $$PublicGuidesTableFilterComposer
    extends Composer<_$JagaDatabase, $PublicGuidesTable> {
  $$PublicGuidesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get summary => $composableBuilder(
    column: $table.summary,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sourceLabel => $composableBuilder(
    column: $table.sourceLabel,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get verifiedAtUtc => $composableBuilder(
    column: $table.verifiedAtUtc,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get dataMode => $composableBuilder(
    column: $table.dataMode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get publicContactPhone => $composableBuilder(
    column: $table.publicContactPhone,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PublicGuidesTableOrderingComposer
    extends Composer<_$JagaDatabase, $PublicGuidesTable> {
  $$PublicGuidesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get summary => $composableBuilder(
    column: $table.summary,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sourceLabel => $composableBuilder(
    column: $table.sourceLabel,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get verifiedAtUtc => $composableBuilder(
    column: $table.verifiedAtUtc,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get dataMode => $composableBuilder(
    column: $table.dataMode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get publicContactPhone => $composableBuilder(
    column: $table.publicContactPhone,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PublicGuidesTableAnnotationComposer
    extends Composer<_$JagaDatabase, $PublicGuidesTable> {
  $$PublicGuidesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get summary =>
      $composableBuilder(column: $table.summary, builder: (column) => column);

  GeneratedColumn<String> get body =>
      $composableBuilder(column: $table.body, builder: (column) => column);

  GeneratedColumn<String> get sourceLabel => $composableBuilder(
    column: $table.sourceLabel,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get verifiedAtUtc => $composableBuilder(
    column: $table.verifiedAtUtc,
    builder: (column) => column,
  );

  GeneratedColumn<String> get dataMode =>
      $composableBuilder(column: $table.dataMode, builder: (column) => column);

  GeneratedColumn<String> get publicContactPhone => $composableBuilder(
    column: $table.publicContactPhone,
    builder: (column) => column,
  );
}

class $$PublicGuidesTableTableManager
    extends
        RootTableManager<
          _$JagaDatabase,
          $PublicGuidesTable,
          PublicGuide,
          $$PublicGuidesTableFilterComposer,
          $$PublicGuidesTableOrderingComposer,
          $$PublicGuidesTableAnnotationComposer,
          $$PublicGuidesTableCreateCompanionBuilder,
          $$PublicGuidesTableUpdateCompanionBuilder,
          (
            PublicGuide,
            BaseReferences<_$JagaDatabase, $PublicGuidesTable, PublicGuide>,
          ),
          PublicGuide,
          PrefetchHooks Function()
        > {
  $$PublicGuidesTableTableManager(_$JagaDatabase db, $PublicGuidesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PublicGuidesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PublicGuidesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PublicGuidesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String> summary = const Value.absent(),
                Value<String> body = const Value.absent(),
                Value<String> sourceLabel = const Value.absent(),
                Value<DateTime> verifiedAtUtc = const Value.absent(),
                Value<String> dataMode = const Value.absent(),
                Value<String?> publicContactPhone = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PublicGuidesCompanion(
                id: id,
                title: title,
                summary: summary,
                body: body,
                sourceLabel: sourceLabel,
                verifiedAtUtc: verifiedAtUtc,
                dataMode: dataMode,
                publicContactPhone: publicContactPhone,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String title,
                required String summary,
                required String body,
                required String sourceLabel,
                required DateTime verifiedAtUtc,
                required String dataMode,
                Value<String?> publicContactPhone = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PublicGuidesCompanion.insert(
                id: id,
                title: title,
                summary: summary,
                body: body,
                sourceLabel: sourceLabel,
                verifiedAtUtc: verifiedAtUtc,
                dataMode: dataMode,
                publicContactPhone: publicContactPhone,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PublicGuidesTable, PublicGuide>(table),
                  BaseReferences<
                    _$JagaDatabase,
                    $PublicGuidesTable,
                    PublicGuide
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$PublicGuidesTableProcessedTableManager =
    ProcessedTableManager<
      _$JagaDatabase,
      $PublicGuidesTable,
      PublicGuide,
      $$PublicGuidesTableFilterComposer,
      $$PublicGuidesTableOrderingComposer,
      $$PublicGuidesTableAnnotationComposer,
      $$PublicGuidesTableCreateCompanionBuilder,
      $$PublicGuidesTableUpdateCompanionBuilder,
      (
        PublicGuide,
        BaseReferences<_$JagaDatabase, $PublicGuidesTable, PublicGuide>,
      ),
      PublicGuide,
      PrefetchHooks Function()
    >;
typedef $$PublicSitesTableCreateCompanionBuilder =
    PublicSitesCompanion Function({
      required String id,
      required String name,
      required String kind,
      required String status,
      required String sourceLabel,
      required String dataMode,
      Value<double?> latitude,
      Value<double?> longitude,
      Value<bool> coordsVerified,
      Value<int?> capacity,
      Value<int?> observedOccupancy,
      Value<DateTime?> reviewedAtUtc,
      Value<String?> publicContactPhone,
      Value<int> rowid,
    });
typedef $$PublicSitesTableUpdateCompanionBuilder =
    PublicSitesCompanion Function({
      Value<String> id,
      Value<String> name,
      Value<String> kind,
      Value<String> status,
      Value<String> sourceLabel,
      Value<String> dataMode,
      Value<double?> latitude,
      Value<double?> longitude,
      Value<bool> coordsVerified,
      Value<int?> capacity,
      Value<int?> observedOccupancy,
      Value<DateTime?> reviewedAtUtc,
      Value<String?> publicContactPhone,
      Value<int> rowid,
    });

class $$PublicSitesTableFilterComposer
    extends Composer<_$JagaDatabase, $PublicSitesTable> {
  $$PublicSitesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sourceLabel => $composableBuilder(
    column: $table.sourceLabel,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get dataMode => $composableBuilder(
    column: $table.dataMode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get latitude => $composableBuilder(
    column: $table.latitude,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get longitude => $composableBuilder(
    column: $table.longitude,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get coordsVerified => $composableBuilder(
    column: $table.coordsVerified,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get capacity => $composableBuilder(
    column: $table.capacity,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get observedOccupancy => $composableBuilder(
    column: $table.observedOccupancy,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get reviewedAtUtc => $composableBuilder(
    column: $table.reviewedAtUtc,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get publicContactPhone => $composableBuilder(
    column: $table.publicContactPhone,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PublicSitesTableOrderingComposer
    extends Composer<_$JagaDatabase, $PublicSitesTable> {
  $$PublicSitesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sourceLabel => $composableBuilder(
    column: $table.sourceLabel,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get dataMode => $composableBuilder(
    column: $table.dataMode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get latitude => $composableBuilder(
    column: $table.latitude,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get longitude => $composableBuilder(
    column: $table.longitude,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get coordsVerified => $composableBuilder(
    column: $table.coordsVerified,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get capacity => $composableBuilder(
    column: $table.capacity,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get observedOccupancy => $composableBuilder(
    column: $table.observedOccupancy,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get reviewedAtUtc => $composableBuilder(
    column: $table.reviewedAtUtc,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get publicContactPhone => $composableBuilder(
    column: $table.publicContactPhone,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PublicSitesTableAnnotationComposer
    extends Composer<_$JagaDatabase, $PublicSitesTable> {
  $$PublicSitesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

  GeneratedColumn<String> get sourceLabel => $composableBuilder(
    column: $table.sourceLabel,
    builder: (column) => column,
  );

  GeneratedColumn<String> get dataMode =>
      $composableBuilder(column: $table.dataMode, builder: (column) => column);

  GeneratedColumn<double> get latitude =>
      $composableBuilder(column: $table.latitude, builder: (column) => column);

  GeneratedColumn<double> get longitude =>
      $composableBuilder(column: $table.longitude, builder: (column) => column);

  GeneratedColumn<bool> get coordsVerified => $composableBuilder(
    column: $table.coordsVerified,
    builder: (column) => column,
  );

  GeneratedColumn<int> get capacity =>
      $composableBuilder(column: $table.capacity, builder: (column) => column);

  GeneratedColumn<int> get observedOccupancy => $composableBuilder(
    column: $table.observedOccupancy,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get reviewedAtUtc => $composableBuilder(
    column: $table.reviewedAtUtc,
    builder: (column) => column,
  );

  GeneratedColumn<String> get publicContactPhone => $composableBuilder(
    column: $table.publicContactPhone,
    builder: (column) => column,
  );
}

class $$PublicSitesTableTableManager
    extends
        RootTableManager<
          _$JagaDatabase,
          $PublicSitesTable,
          PublicSite,
          $$PublicSitesTableFilterComposer,
          $$PublicSitesTableOrderingComposer,
          $$PublicSitesTableAnnotationComposer,
          $$PublicSitesTableCreateCompanionBuilder,
          $$PublicSitesTableUpdateCompanionBuilder,
          (
            PublicSite,
            BaseReferences<_$JagaDatabase, $PublicSitesTable, PublicSite>,
          ),
          PublicSite,
          PrefetchHooks Function()
        > {
  $$PublicSitesTableTableManager(_$JagaDatabase db, $PublicSitesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PublicSitesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PublicSitesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PublicSitesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String> kind = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<String> sourceLabel = const Value.absent(),
                Value<String> dataMode = const Value.absent(),
                Value<double?> latitude = const Value.absent(),
                Value<double?> longitude = const Value.absent(),
                Value<bool> coordsVerified = const Value.absent(),
                Value<int?> capacity = const Value.absent(),
                Value<int?> observedOccupancy = const Value.absent(),
                Value<DateTime?> reviewedAtUtc = const Value.absent(),
                Value<String?> publicContactPhone = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PublicSitesCompanion(
                id: id,
                name: name,
                kind: kind,
                status: status,
                sourceLabel: sourceLabel,
                dataMode: dataMode,
                latitude: latitude,
                longitude: longitude,
                coordsVerified: coordsVerified,
                capacity: capacity,
                observedOccupancy: observedOccupancy,
                reviewedAtUtc: reviewedAtUtc,
                publicContactPhone: publicContactPhone,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String name,
                required String kind,
                required String status,
                required String sourceLabel,
                required String dataMode,
                Value<double?> latitude = const Value.absent(),
                Value<double?> longitude = const Value.absent(),
                Value<bool> coordsVerified = const Value.absent(),
                Value<int?> capacity = const Value.absent(),
                Value<int?> observedOccupancy = const Value.absent(),
                Value<DateTime?> reviewedAtUtc = const Value.absent(),
                Value<String?> publicContactPhone = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PublicSitesCompanion.insert(
                id: id,
                name: name,
                kind: kind,
                status: status,
                sourceLabel: sourceLabel,
                dataMode: dataMode,
                latitude: latitude,
                longitude: longitude,
                coordsVerified: coordsVerified,
                capacity: capacity,
                observedOccupancy: observedOccupancy,
                reviewedAtUtc: reviewedAtUtc,
                publicContactPhone: publicContactPhone,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PublicSitesTable, PublicSite>(table),
                  BaseReferences<_$JagaDatabase, $PublicSitesTable, PublicSite>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$PublicSitesTableProcessedTableManager =
    ProcessedTableManager<
      _$JagaDatabase,
      $PublicSitesTable,
      PublicSite,
      $$PublicSitesTableFilterComposer,
      $$PublicSitesTableOrderingComposer,
      $$PublicSitesTableAnnotationComposer,
      $$PublicSitesTableCreateCompanionBuilder,
      $$PublicSitesTableUpdateCompanionBuilder,
      (
        PublicSite,
        BaseReferences<_$JagaDatabase, $PublicSitesTable, PublicSite>,
      ),
      PublicSite,
      PrefetchHooks Function()
    >;
typedef $$SessionMetasTableCreateCompanionBuilder =
    SessionMetasCompanion Function({
      required String accountId,
      required String membershipId,
      required String communityId,
      Value<String?> communityLabel,
      Value<String?> areaId,
      required String role,
      Value<String> appMode,
      Value<String> dataMode,
      Value<String?> deviceId,
      Value<String?> keyId,
      Value<String?> leaseId,
      Value<int> scopeEpoch,
      Value<bool> mustChangePassword,
      Value<String> leaseStatus,
      Value<DateTime?> leaseIssuedAtUtc,
      Value<DateTime?> leaseExpiresAtUtc,
      Value<int> rowid,
    });
typedef $$SessionMetasTableUpdateCompanionBuilder =
    SessionMetasCompanion Function({
      Value<String> accountId,
      Value<String> membershipId,
      Value<String> communityId,
      Value<String?> communityLabel,
      Value<String?> areaId,
      Value<String> role,
      Value<String> appMode,
      Value<String> dataMode,
      Value<String?> deviceId,
      Value<String?> keyId,
      Value<String?> leaseId,
      Value<int> scopeEpoch,
      Value<bool> mustChangePassword,
      Value<String> leaseStatus,
      Value<DateTime?> leaseIssuedAtUtc,
      Value<DateTime?> leaseExpiresAtUtc,
      Value<int> rowid,
    });

class $$SessionMetasTableFilterComposer
    extends Composer<_$JagaDatabase, $SessionMetasTable> {
  $$SessionMetasTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get membershipId => $composableBuilder(
    column: $table.membershipId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get communityId => $composableBuilder(
    column: $table.communityId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get communityLabel => $composableBuilder(
    column: $table.communityLabel,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get areaId => $composableBuilder(
    column: $table.areaId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get role => $composableBuilder(
    column: $table.role,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get appMode => $composableBuilder(
    column: $table.appMode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get dataMode => $composableBuilder(
    column: $table.dataMode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get deviceId => $composableBuilder(
    column: $table.deviceId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get keyId => $composableBuilder(
    column: $table.keyId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get leaseId => $composableBuilder(
    column: $table.leaseId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get scopeEpoch => $composableBuilder(
    column: $table.scopeEpoch,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get mustChangePassword => $composableBuilder(
    column: $table.mustChangePassword,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get leaseStatus => $composableBuilder(
    column: $table.leaseStatus,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get leaseIssuedAtUtc => $composableBuilder(
    column: $table.leaseIssuedAtUtc,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get leaseExpiresAtUtc => $composableBuilder(
    column: $table.leaseExpiresAtUtc,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SessionMetasTableOrderingComposer
    extends Composer<_$JagaDatabase, $SessionMetasTable> {
  $$SessionMetasTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get membershipId => $composableBuilder(
    column: $table.membershipId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get communityId => $composableBuilder(
    column: $table.communityId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get communityLabel => $composableBuilder(
    column: $table.communityLabel,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get areaId => $composableBuilder(
    column: $table.areaId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get role => $composableBuilder(
    column: $table.role,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get appMode => $composableBuilder(
    column: $table.appMode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get dataMode => $composableBuilder(
    column: $table.dataMode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get deviceId => $composableBuilder(
    column: $table.deviceId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get keyId => $composableBuilder(
    column: $table.keyId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get leaseId => $composableBuilder(
    column: $table.leaseId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get scopeEpoch => $composableBuilder(
    column: $table.scopeEpoch,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get mustChangePassword => $composableBuilder(
    column: $table.mustChangePassword,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get leaseStatus => $composableBuilder(
    column: $table.leaseStatus,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get leaseIssuedAtUtc => $composableBuilder(
    column: $table.leaseIssuedAtUtc,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get leaseExpiresAtUtc => $composableBuilder(
    column: $table.leaseExpiresAtUtc,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SessionMetasTableAnnotationComposer
    extends Composer<_$JagaDatabase, $SessionMetasTable> {
  $$SessionMetasTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get accountId =>
      $composableBuilder(column: $table.accountId, builder: (column) => column);

  GeneratedColumn<String> get membershipId => $composableBuilder(
    column: $table.membershipId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get communityId => $composableBuilder(
    column: $table.communityId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get communityLabel => $composableBuilder(
    column: $table.communityLabel,
    builder: (column) => column,
  );

  GeneratedColumn<String> get areaId =>
      $composableBuilder(column: $table.areaId, builder: (column) => column);

  GeneratedColumn<String> get role =>
      $composableBuilder(column: $table.role, builder: (column) => column);

  GeneratedColumn<String> get appMode =>
      $composableBuilder(column: $table.appMode, builder: (column) => column);

  GeneratedColumn<String> get dataMode =>
      $composableBuilder(column: $table.dataMode, builder: (column) => column);

  GeneratedColumn<String> get deviceId =>
      $composableBuilder(column: $table.deviceId, builder: (column) => column);

  GeneratedColumn<String> get keyId =>
      $composableBuilder(column: $table.keyId, builder: (column) => column);

  GeneratedColumn<String> get leaseId =>
      $composableBuilder(column: $table.leaseId, builder: (column) => column);

  GeneratedColumn<int> get scopeEpoch => $composableBuilder(
    column: $table.scopeEpoch,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get mustChangePassword => $composableBuilder(
    column: $table.mustChangePassword,
    builder: (column) => column,
  );

  GeneratedColumn<String> get leaseStatus => $composableBuilder(
    column: $table.leaseStatus,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get leaseIssuedAtUtc => $composableBuilder(
    column: $table.leaseIssuedAtUtc,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get leaseExpiresAtUtc => $composableBuilder(
    column: $table.leaseExpiresAtUtc,
    builder: (column) => column,
  );
}

class $$SessionMetasTableTableManager
    extends
        RootTableManager<
          _$JagaDatabase,
          $SessionMetasTable,
          SessionMeta,
          $$SessionMetasTableFilterComposer,
          $$SessionMetasTableOrderingComposer,
          $$SessionMetasTableAnnotationComposer,
          $$SessionMetasTableCreateCompanionBuilder,
          $$SessionMetasTableUpdateCompanionBuilder,
          (
            SessionMeta,
            BaseReferences<_$JagaDatabase, $SessionMetasTable, SessionMeta>,
          ),
          SessionMeta,
          PrefetchHooks Function()
        > {
  $$SessionMetasTableTableManager(_$JagaDatabase db, $SessionMetasTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SessionMetasTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SessionMetasTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SessionMetasTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> accountId = const Value.absent(),
                Value<String> membershipId = const Value.absent(),
                Value<String> communityId = const Value.absent(),
                Value<String?> communityLabel = const Value.absent(),
                Value<String?> areaId = const Value.absent(),
                Value<String> role = const Value.absent(),
                Value<String> appMode = const Value.absent(),
                Value<String> dataMode = const Value.absent(),
                Value<String?> deviceId = const Value.absent(),
                Value<String?> keyId = const Value.absent(),
                Value<String?> leaseId = const Value.absent(),
                Value<int> scopeEpoch = const Value.absent(),
                Value<bool> mustChangePassword = const Value.absent(),
                Value<String> leaseStatus = const Value.absent(),
                Value<DateTime?> leaseIssuedAtUtc = const Value.absent(),
                Value<DateTime?> leaseExpiresAtUtc = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SessionMetasCompanion(
                accountId: accountId,
                membershipId: membershipId,
                communityId: communityId,
                communityLabel: communityLabel,
                areaId: areaId,
                role: role,
                appMode: appMode,
                dataMode: dataMode,
                deviceId: deviceId,
                keyId: keyId,
                leaseId: leaseId,
                scopeEpoch: scopeEpoch,
                mustChangePassword: mustChangePassword,
                leaseStatus: leaseStatus,
                leaseIssuedAtUtc: leaseIssuedAtUtc,
                leaseExpiresAtUtc: leaseExpiresAtUtc,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String accountId,
                required String membershipId,
                required String communityId,
                Value<String?> communityLabel = const Value.absent(),
                Value<String?> areaId = const Value.absent(),
                required String role,
                Value<String> appMode = const Value.absent(),
                Value<String> dataMode = const Value.absent(),
                Value<String?> deviceId = const Value.absent(),
                Value<String?> keyId = const Value.absent(),
                Value<String?> leaseId = const Value.absent(),
                Value<int> scopeEpoch = const Value.absent(),
                Value<bool> mustChangePassword = const Value.absent(),
                Value<String> leaseStatus = const Value.absent(),
                Value<DateTime?> leaseIssuedAtUtc = const Value.absent(),
                Value<DateTime?> leaseExpiresAtUtc = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SessionMetasCompanion.insert(
                accountId: accountId,
                membershipId: membershipId,
                communityId: communityId,
                communityLabel: communityLabel,
                areaId: areaId,
                role: role,
                appMode: appMode,
                dataMode: dataMode,
                deviceId: deviceId,
                keyId: keyId,
                leaseId: leaseId,
                scopeEpoch: scopeEpoch,
                mustChangePassword: mustChangePassword,
                leaseStatus: leaseStatus,
                leaseIssuedAtUtc: leaseIssuedAtUtc,
                leaseExpiresAtUtc: leaseExpiresAtUtc,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SessionMetasTable, SessionMeta>(table),
                  BaseReferences<
                    _$JagaDatabase,
                    $SessionMetasTable,
                    SessionMeta
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SessionMetasTableProcessedTableManager =
    ProcessedTableManager<
      _$JagaDatabase,
      $SessionMetasTable,
      SessionMeta,
      $$SessionMetasTableFilterComposer,
      $$SessionMetasTableOrderingComposer,
      $$SessionMetasTableAnnotationComposer,
      $$SessionMetasTableCreateCompanionBuilder,
      $$SessionMetasTableUpdateCompanionBuilder,
      (
        SessionMeta,
        BaseReferences<_$JagaDatabase, $SessionMetasTable, SessionMeta>,
      ),
      SessionMeta,
      PrefetchHooks Function()
    >;
typedef $$ScopedCyclesTableCreateCompanionBuilder =
    ScopedCyclesCompanion Function({
      required String id,
      required String accountId,
      required String communityId,
      required String mode,
      required String reportVersionId,
      required String status,
      required int snapshotHouseholdCount,
      required int confirmedHouseholdCount,
      required int version,
      Value<DateTime?> openedAtUtc,
      Value<int> rowid,
    });
typedef $$ScopedCyclesTableUpdateCompanionBuilder =
    ScopedCyclesCompanion Function({
      Value<String> id,
      Value<String> accountId,
      Value<String> communityId,
      Value<String> mode,
      Value<String> reportVersionId,
      Value<String> status,
      Value<int> snapshotHouseholdCount,
      Value<int> confirmedHouseholdCount,
      Value<int> version,
      Value<DateTime?> openedAtUtc,
      Value<int> rowid,
    });

class $$ScopedCyclesTableFilterComposer
    extends Composer<_$JagaDatabase, $ScopedCyclesTable> {
  $$ScopedCyclesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get communityId => $composableBuilder(
    column: $table.communityId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mode => $composableBuilder(
    column: $table.mode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get reportVersionId => $composableBuilder(
    column: $table.reportVersionId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get snapshotHouseholdCount => $composableBuilder(
    column: $table.snapshotHouseholdCount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get confirmedHouseholdCount => $composableBuilder(
    column: $table.confirmedHouseholdCount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get openedAtUtc => $composableBuilder(
    column: $table.openedAtUtc,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ScopedCyclesTableOrderingComposer
    extends Composer<_$JagaDatabase, $ScopedCyclesTable> {
  $$ScopedCyclesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get communityId => $composableBuilder(
    column: $table.communityId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mode => $composableBuilder(
    column: $table.mode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get reportVersionId => $composableBuilder(
    column: $table.reportVersionId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get snapshotHouseholdCount => $composableBuilder(
    column: $table.snapshotHouseholdCount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get confirmedHouseholdCount => $composableBuilder(
    column: $table.confirmedHouseholdCount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get openedAtUtc => $composableBuilder(
    column: $table.openedAtUtc,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ScopedCyclesTableAnnotationComposer
    extends Composer<_$JagaDatabase, $ScopedCyclesTable> {
  $$ScopedCyclesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get accountId =>
      $composableBuilder(column: $table.accountId, builder: (column) => column);

  GeneratedColumn<String> get communityId => $composableBuilder(
    column: $table.communityId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get mode =>
      $composableBuilder(column: $table.mode, builder: (column) => column);

  GeneratedColumn<String> get reportVersionId => $composableBuilder(
    column: $table.reportVersionId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

  GeneratedColumn<int> get snapshotHouseholdCount => $composableBuilder(
    column: $table.snapshotHouseholdCount,
    builder: (column) => column,
  );

  GeneratedColumn<int> get confirmedHouseholdCount => $composableBuilder(
    column: $table.confirmedHouseholdCount,
    builder: (column) => column,
  );

  GeneratedColumn<int> get version =>
      $composableBuilder(column: $table.version, builder: (column) => column);

  GeneratedColumn<DateTime> get openedAtUtc => $composableBuilder(
    column: $table.openedAtUtc,
    builder: (column) => column,
  );
}

class $$ScopedCyclesTableTableManager
    extends
        RootTableManager<
          _$JagaDatabase,
          $ScopedCyclesTable,
          ScopedCycle,
          $$ScopedCyclesTableFilterComposer,
          $$ScopedCyclesTableOrderingComposer,
          $$ScopedCyclesTableAnnotationComposer,
          $$ScopedCyclesTableCreateCompanionBuilder,
          $$ScopedCyclesTableUpdateCompanionBuilder,
          (
            ScopedCycle,
            BaseReferences<_$JagaDatabase, $ScopedCyclesTable, ScopedCycle>,
          ),
          ScopedCycle,
          PrefetchHooks Function()
        > {
  $$ScopedCyclesTableTableManager(_$JagaDatabase db, $ScopedCyclesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ScopedCyclesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ScopedCyclesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ScopedCyclesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> accountId = const Value.absent(),
                Value<String> communityId = const Value.absent(),
                Value<String> mode = const Value.absent(),
                Value<String> reportVersionId = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<int> snapshotHouseholdCount = const Value.absent(),
                Value<int> confirmedHouseholdCount = const Value.absent(),
                Value<int> version = const Value.absent(),
                Value<DateTime?> openedAtUtc = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ScopedCyclesCompanion(
                id: id,
                accountId: accountId,
                communityId: communityId,
                mode: mode,
                reportVersionId: reportVersionId,
                status: status,
                snapshotHouseholdCount: snapshotHouseholdCount,
                confirmedHouseholdCount: confirmedHouseholdCount,
                version: version,
                openedAtUtc: openedAtUtc,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String accountId,
                required String communityId,
                required String mode,
                required String reportVersionId,
                required String status,
                required int snapshotHouseholdCount,
                required int confirmedHouseholdCount,
                required int version,
                Value<DateTime?> openedAtUtc = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ScopedCyclesCompanion.insert(
                id: id,
                accountId: accountId,
                communityId: communityId,
                mode: mode,
                reportVersionId: reportVersionId,
                status: status,
                snapshotHouseholdCount: snapshotHouseholdCount,
                confirmedHouseholdCount: confirmedHouseholdCount,
                version: version,
                openedAtUtc: openedAtUtc,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ScopedCyclesTable, ScopedCycle>(table),
                  BaseReferences<
                    _$JagaDatabase,
                    $ScopedCyclesTable,
                    ScopedCycle
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ScopedCyclesTableProcessedTableManager =
    ProcessedTableManager<
      _$JagaDatabase,
      $ScopedCyclesTable,
      ScopedCycle,
      $$ScopedCyclesTableFilterComposer,
      $$ScopedCyclesTableOrderingComposer,
      $$ScopedCyclesTableAnnotationComposer,
      $$ScopedCyclesTableCreateCompanionBuilder,
      $$ScopedCyclesTableUpdateCompanionBuilder,
      (
        ScopedCycle,
        BaseReferences<_$JagaDatabase, $ScopedCyclesTable, ScopedCycle>,
      ),
      ScopedCycle,
      PrefetchHooks Function()
    >;
typedef $$ScopedOperationsTableCreateCompanionBuilder =
    ScopedOperationsCompanion Function({
      required String id,
      required String accountId,
      required String communityId,
      required String mode,
      required String volcanoId,
      required String authorityRef,
      required String authoritySource,
      required String status,
      required int targetPersonCount,
      required int verifiedCount,
      required int conflictCount,
      required int version,
      Value<DateTime?> issuedAtUtc,
      Value<int> rowid,
    });
typedef $$ScopedOperationsTableUpdateCompanionBuilder =
    ScopedOperationsCompanion Function({
      Value<String> id,
      Value<String> accountId,
      Value<String> communityId,
      Value<String> mode,
      Value<String> volcanoId,
      Value<String> authorityRef,
      Value<String> authoritySource,
      Value<String> status,
      Value<int> targetPersonCount,
      Value<int> verifiedCount,
      Value<int> conflictCount,
      Value<int> version,
      Value<DateTime?> issuedAtUtc,
      Value<int> rowid,
    });

class $$ScopedOperationsTableFilterComposer
    extends Composer<_$JagaDatabase, $ScopedOperationsTable> {
  $$ScopedOperationsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get communityId => $composableBuilder(
    column: $table.communityId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mode => $composableBuilder(
    column: $table.mode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get volcanoId => $composableBuilder(
    column: $table.volcanoId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get authorityRef => $composableBuilder(
    column: $table.authorityRef,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get authoritySource => $composableBuilder(
    column: $table.authoritySource,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get targetPersonCount => $composableBuilder(
    column: $table.targetPersonCount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get verifiedCount => $composableBuilder(
    column: $table.verifiedCount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get conflictCount => $composableBuilder(
    column: $table.conflictCount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get issuedAtUtc => $composableBuilder(
    column: $table.issuedAtUtc,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ScopedOperationsTableOrderingComposer
    extends Composer<_$JagaDatabase, $ScopedOperationsTable> {
  $$ScopedOperationsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get communityId => $composableBuilder(
    column: $table.communityId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mode => $composableBuilder(
    column: $table.mode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get volcanoId => $composableBuilder(
    column: $table.volcanoId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get authorityRef => $composableBuilder(
    column: $table.authorityRef,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get authoritySource => $composableBuilder(
    column: $table.authoritySource,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get targetPersonCount => $composableBuilder(
    column: $table.targetPersonCount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get verifiedCount => $composableBuilder(
    column: $table.verifiedCount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get conflictCount => $composableBuilder(
    column: $table.conflictCount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get issuedAtUtc => $composableBuilder(
    column: $table.issuedAtUtc,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ScopedOperationsTableAnnotationComposer
    extends Composer<_$JagaDatabase, $ScopedOperationsTable> {
  $$ScopedOperationsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get accountId =>
      $composableBuilder(column: $table.accountId, builder: (column) => column);

  GeneratedColumn<String> get communityId => $composableBuilder(
    column: $table.communityId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get mode =>
      $composableBuilder(column: $table.mode, builder: (column) => column);

  GeneratedColumn<String> get volcanoId =>
      $composableBuilder(column: $table.volcanoId, builder: (column) => column);

  GeneratedColumn<String> get authorityRef => $composableBuilder(
    column: $table.authorityRef,
    builder: (column) => column,
  );

  GeneratedColumn<String> get authoritySource => $composableBuilder(
    column: $table.authoritySource,
    builder: (column) => column,
  );

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

  GeneratedColumn<int> get targetPersonCount => $composableBuilder(
    column: $table.targetPersonCount,
    builder: (column) => column,
  );

  GeneratedColumn<int> get verifiedCount => $composableBuilder(
    column: $table.verifiedCount,
    builder: (column) => column,
  );

  GeneratedColumn<int> get conflictCount => $composableBuilder(
    column: $table.conflictCount,
    builder: (column) => column,
  );

  GeneratedColumn<int> get version =>
      $composableBuilder(column: $table.version, builder: (column) => column);

  GeneratedColumn<DateTime> get issuedAtUtc => $composableBuilder(
    column: $table.issuedAtUtc,
    builder: (column) => column,
  );
}

class $$ScopedOperationsTableTableManager
    extends
        RootTableManager<
          _$JagaDatabase,
          $ScopedOperationsTable,
          ScopedOperation,
          $$ScopedOperationsTableFilterComposer,
          $$ScopedOperationsTableOrderingComposer,
          $$ScopedOperationsTableAnnotationComposer,
          $$ScopedOperationsTableCreateCompanionBuilder,
          $$ScopedOperationsTableUpdateCompanionBuilder,
          (
            ScopedOperation,
            BaseReferences<
              _$JagaDatabase,
              $ScopedOperationsTable,
              ScopedOperation
            >,
          ),
          ScopedOperation,
          PrefetchHooks Function()
        > {
  $$ScopedOperationsTableTableManager(
    _$JagaDatabase db,
    $ScopedOperationsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ScopedOperationsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ScopedOperationsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ScopedOperationsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> accountId = const Value.absent(),
                Value<String> communityId = const Value.absent(),
                Value<String> mode = const Value.absent(),
                Value<String> volcanoId = const Value.absent(),
                Value<String> authorityRef = const Value.absent(),
                Value<String> authoritySource = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<int> targetPersonCount = const Value.absent(),
                Value<int> verifiedCount = const Value.absent(),
                Value<int> conflictCount = const Value.absent(),
                Value<int> version = const Value.absent(),
                Value<DateTime?> issuedAtUtc = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ScopedOperationsCompanion(
                id: id,
                accountId: accountId,
                communityId: communityId,
                mode: mode,
                volcanoId: volcanoId,
                authorityRef: authorityRef,
                authoritySource: authoritySource,
                status: status,
                targetPersonCount: targetPersonCount,
                verifiedCount: verifiedCount,
                conflictCount: conflictCount,
                version: version,
                issuedAtUtc: issuedAtUtc,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String accountId,
                required String communityId,
                required String mode,
                required String volcanoId,
                required String authorityRef,
                required String authoritySource,
                required String status,
                required int targetPersonCount,
                required int verifiedCount,
                required int conflictCount,
                required int version,
                Value<DateTime?> issuedAtUtc = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ScopedOperationsCompanion.insert(
                id: id,
                accountId: accountId,
                communityId: communityId,
                mode: mode,
                volcanoId: volcanoId,
                authorityRef: authorityRef,
                authoritySource: authoritySource,
                status: status,
                targetPersonCount: targetPersonCount,
                verifiedCount: verifiedCount,
                conflictCount: conflictCount,
                version: version,
                issuedAtUtc: issuedAtUtc,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ScopedOperationsTable, ScopedOperation>(table),
                  BaseReferences<
                    _$JagaDatabase,
                    $ScopedOperationsTable,
                    ScopedOperation
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ScopedOperationsTableProcessedTableManager =
    ProcessedTableManager<
      _$JagaDatabase,
      $ScopedOperationsTable,
      ScopedOperation,
      $$ScopedOperationsTableFilterComposer,
      $$ScopedOperationsTableOrderingComposer,
      $$ScopedOperationsTableAnnotationComposer,
      $$ScopedOperationsTableCreateCompanionBuilder,
      $$ScopedOperationsTableUpdateCompanionBuilder,
      (
        ScopedOperation,
        BaseReferences<_$JagaDatabase, $ScopedOperationsTable, ScopedOperation>,
      ),
      ScopedOperation,
      PrefetchHooks Function()
    >;
typedef $$ScopedHouseholdsTableCreateCompanionBuilder =
    ScopedHouseholdsCompanion Function({
      required String id,
      required String accountId,
      required String communityId,
      required String mode,
      required String areaId,
      required String areaLabel,
      required String localCode,
      required int memberCount,
      Value<bool> acknowledgedCurrentCycle,
      required int version,
      Value<int> rowid,
    });
typedef $$ScopedHouseholdsTableUpdateCompanionBuilder =
    ScopedHouseholdsCompanion Function({
      Value<String> id,
      Value<String> accountId,
      Value<String> communityId,
      Value<String> mode,
      Value<String> areaId,
      Value<String> areaLabel,
      Value<String> localCode,
      Value<int> memberCount,
      Value<bool> acknowledgedCurrentCycle,
      Value<int> version,
      Value<int> rowid,
    });

class $$ScopedHouseholdsTableFilterComposer
    extends Composer<_$JagaDatabase, $ScopedHouseholdsTable> {
  $$ScopedHouseholdsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get communityId => $composableBuilder(
    column: $table.communityId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mode => $composableBuilder(
    column: $table.mode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get areaId => $composableBuilder(
    column: $table.areaId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get areaLabel => $composableBuilder(
    column: $table.areaLabel,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get localCode => $composableBuilder(
    column: $table.localCode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get memberCount => $composableBuilder(
    column: $table.memberCount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get acknowledgedCurrentCycle => $composableBuilder(
    column: $table.acknowledgedCurrentCycle,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ScopedHouseholdsTableOrderingComposer
    extends Composer<_$JagaDatabase, $ScopedHouseholdsTable> {
  $$ScopedHouseholdsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get communityId => $composableBuilder(
    column: $table.communityId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mode => $composableBuilder(
    column: $table.mode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get areaId => $composableBuilder(
    column: $table.areaId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get areaLabel => $composableBuilder(
    column: $table.areaLabel,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get localCode => $composableBuilder(
    column: $table.localCode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get memberCount => $composableBuilder(
    column: $table.memberCount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get acknowledgedCurrentCycle => $composableBuilder(
    column: $table.acknowledgedCurrentCycle,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ScopedHouseholdsTableAnnotationComposer
    extends Composer<_$JagaDatabase, $ScopedHouseholdsTable> {
  $$ScopedHouseholdsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get accountId =>
      $composableBuilder(column: $table.accountId, builder: (column) => column);

  GeneratedColumn<String> get communityId => $composableBuilder(
    column: $table.communityId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get mode =>
      $composableBuilder(column: $table.mode, builder: (column) => column);

  GeneratedColumn<String> get areaId =>
      $composableBuilder(column: $table.areaId, builder: (column) => column);

  GeneratedColumn<String> get areaLabel =>
      $composableBuilder(column: $table.areaLabel, builder: (column) => column);

  GeneratedColumn<String> get localCode =>
      $composableBuilder(column: $table.localCode, builder: (column) => column);

  GeneratedColumn<int> get memberCount => $composableBuilder(
    column: $table.memberCount,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get acknowledgedCurrentCycle => $composableBuilder(
    column: $table.acknowledgedCurrentCycle,
    builder: (column) => column,
  );

  GeneratedColumn<int> get version =>
      $composableBuilder(column: $table.version, builder: (column) => column);
}

class $$ScopedHouseholdsTableTableManager
    extends
        RootTableManager<
          _$JagaDatabase,
          $ScopedHouseholdsTable,
          ScopedHousehold,
          $$ScopedHouseholdsTableFilterComposer,
          $$ScopedHouseholdsTableOrderingComposer,
          $$ScopedHouseholdsTableAnnotationComposer,
          $$ScopedHouseholdsTableCreateCompanionBuilder,
          $$ScopedHouseholdsTableUpdateCompanionBuilder,
          (
            ScopedHousehold,
            BaseReferences<
              _$JagaDatabase,
              $ScopedHouseholdsTable,
              ScopedHousehold
            >,
          ),
          ScopedHousehold,
          PrefetchHooks Function()
        > {
  $$ScopedHouseholdsTableTableManager(
    _$JagaDatabase db,
    $ScopedHouseholdsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ScopedHouseholdsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ScopedHouseholdsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ScopedHouseholdsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> accountId = const Value.absent(),
                Value<String> communityId = const Value.absent(),
                Value<String> mode = const Value.absent(),
                Value<String> areaId = const Value.absent(),
                Value<String> areaLabel = const Value.absent(),
                Value<String> localCode = const Value.absent(),
                Value<int> memberCount = const Value.absent(),
                Value<bool> acknowledgedCurrentCycle = const Value.absent(),
                Value<int> version = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ScopedHouseholdsCompanion(
                id: id,
                accountId: accountId,
                communityId: communityId,
                mode: mode,
                areaId: areaId,
                areaLabel: areaLabel,
                localCode: localCode,
                memberCount: memberCount,
                acknowledgedCurrentCycle: acknowledgedCurrentCycle,
                version: version,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String accountId,
                required String communityId,
                required String mode,
                required String areaId,
                required String areaLabel,
                required String localCode,
                required int memberCount,
                Value<bool> acknowledgedCurrentCycle = const Value.absent(),
                required int version,
                Value<int> rowid = const Value.absent(),
              }) => ScopedHouseholdsCompanion.insert(
                id: id,
                accountId: accountId,
                communityId: communityId,
                mode: mode,
                areaId: areaId,
                areaLabel: areaLabel,
                localCode: localCode,
                memberCount: memberCount,
                acknowledgedCurrentCycle: acknowledgedCurrentCycle,
                version: version,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ScopedHouseholdsTable, ScopedHousehold>(table),
                  BaseReferences<
                    _$JagaDatabase,
                    $ScopedHouseholdsTable,
                    ScopedHousehold
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ScopedHouseholdsTableProcessedTableManager =
    ProcessedTableManager<
      _$JagaDatabase,
      $ScopedHouseholdsTable,
      ScopedHousehold,
      $$ScopedHouseholdsTableFilterComposer,
      $$ScopedHouseholdsTableOrderingComposer,
      $$ScopedHouseholdsTableAnnotationComposer,
      $$ScopedHouseholdsTableCreateCompanionBuilder,
      $$ScopedHouseholdsTableUpdateCompanionBuilder,
      (
        ScopedHousehold,
        BaseReferences<_$JagaDatabase, $ScopedHouseholdsTable, ScopedHousehold>,
      ),
      ScopedHousehold,
      PrefetchHooks Function()
    >;
typedef $$ScopedResidentsTableCreateCompanionBuilder =
    ScopedResidentsCompanion Function({
      required String id,
      required String accountId,
      required String communityId,
      required String mode,
      required String householdId,
      required String areaId,
      required String areaLabel,
      required String displayName,
      Value<String?> ageBand,
      required String priorityBand,
      Value<String> needCodesJson,
      required String whereabouts,
      Value<String?> verifiedSiteId,
      Value<bool> hasConflict,
      required int version,
      Value<int> rowid,
    });
typedef $$ScopedResidentsTableUpdateCompanionBuilder =
    ScopedResidentsCompanion Function({
      Value<String> id,
      Value<String> accountId,
      Value<String> communityId,
      Value<String> mode,
      Value<String> householdId,
      Value<String> areaId,
      Value<String> areaLabel,
      Value<String> displayName,
      Value<String?> ageBand,
      Value<String> priorityBand,
      Value<String> needCodesJson,
      Value<String> whereabouts,
      Value<String?> verifiedSiteId,
      Value<bool> hasConflict,
      Value<int> version,
      Value<int> rowid,
    });

class $$ScopedResidentsTableFilterComposer
    extends Composer<_$JagaDatabase, $ScopedResidentsTable> {
  $$ScopedResidentsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get communityId => $composableBuilder(
    column: $table.communityId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mode => $composableBuilder(
    column: $table.mode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get householdId => $composableBuilder(
    column: $table.householdId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get areaId => $composableBuilder(
    column: $table.areaId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get areaLabel => $composableBuilder(
    column: $table.areaLabel,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get ageBand => $composableBuilder(
    column: $table.ageBand,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get priorityBand => $composableBuilder(
    column: $table.priorityBand,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get needCodesJson => $composableBuilder(
    column: $table.needCodesJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get whereabouts => $composableBuilder(
    column: $table.whereabouts,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get verifiedSiteId => $composableBuilder(
    column: $table.verifiedSiteId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get hasConflict => $composableBuilder(
    column: $table.hasConflict,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ScopedResidentsTableOrderingComposer
    extends Composer<_$JagaDatabase, $ScopedResidentsTable> {
  $$ScopedResidentsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get communityId => $composableBuilder(
    column: $table.communityId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mode => $composableBuilder(
    column: $table.mode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get householdId => $composableBuilder(
    column: $table.householdId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get areaId => $composableBuilder(
    column: $table.areaId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get areaLabel => $composableBuilder(
    column: $table.areaLabel,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get ageBand => $composableBuilder(
    column: $table.ageBand,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get priorityBand => $composableBuilder(
    column: $table.priorityBand,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get needCodesJson => $composableBuilder(
    column: $table.needCodesJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get whereabouts => $composableBuilder(
    column: $table.whereabouts,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get verifiedSiteId => $composableBuilder(
    column: $table.verifiedSiteId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get hasConflict => $composableBuilder(
    column: $table.hasConflict,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ScopedResidentsTableAnnotationComposer
    extends Composer<_$JagaDatabase, $ScopedResidentsTable> {
  $$ScopedResidentsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get accountId =>
      $composableBuilder(column: $table.accountId, builder: (column) => column);

  GeneratedColumn<String> get communityId => $composableBuilder(
    column: $table.communityId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get mode =>
      $composableBuilder(column: $table.mode, builder: (column) => column);

  GeneratedColumn<String> get householdId => $composableBuilder(
    column: $table.householdId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get areaId =>
      $composableBuilder(column: $table.areaId, builder: (column) => column);

  GeneratedColumn<String> get areaLabel =>
      $composableBuilder(column: $table.areaLabel, builder: (column) => column);

  GeneratedColumn<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => column,
  );

  GeneratedColumn<String> get ageBand =>
      $composableBuilder(column: $table.ageBand, builder: (column) => column);

  GeneratedColumn<String> get priorityBand => $composableBuilder(
    column: $table.priorityBand,
    builder: (column) => column,
  );

  GeneratedColumn<String> get needCodesJson => $composableBuilder(
    column: $table.needCodesJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get whereabouts => $composableBuilder(
    column: $table.whereabouts,
    builder: (column) => column,
  );

  GeneratedColumn<String> get verifiedSiteId => $composableBuilder(
    column: $table.verifiedSiteId,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get hasConflict => $composableBuilder(
    column: $table.hasConflict,
    builder: (column) => column,
  );

  GeneratedColumn<int> get version =>
      $composableBuilder(column: $table.version, builder: (column) => column);
}

class $$ScopedResidentsTableTableManager
    extends
        RootTableManager<
          _$JagaDatabase,
          $ScopedResidentsTable,
          ScopedResident,
          $$ScopedResidentsTableFilterComposer,
          $$ScopedResidentsTableOrderingComposer,
          $$ScopedResidentsTableAnnotationComposer,
          $$ScopedResidentsTableCreateCompanionBuilder,
          $$ScopedResidentsTableUpdateCompanionBuilder,
          (
            ScopedResident,
            BaseReferences<
              _$JagaDatabase,
              $ScopedResidentsTable,
              ScopedResident
            >,
          ),
          ScopedResident,
          PrefetchHooks Function()
        > {
  $$ScopedResidentsTableTableManager(
    _$JagaDatabase db,
    $ScopedResidentsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ScopedResidentsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ScopedResidentsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ScopedResidentsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> accountId = const Value.absent(),
                Value<String> communityId = const Value.absent(),
                Value<String> mode = const Value.absent(),
                Value<String> householdId = const Value.absent(),
                Value<String> areaId = const Value.absent(),
                Value<String> areaLabel = const Value.absent(),
                Value<String> displayName = const Value.absent(),
                Value<String?> ageBand = const Value.absent(),
                Value<String> priorityBand = const Value.absent(),
                Value<String> needCodesJson = const Value.absent(),
                Value<String> whereabouts = const Value.absent(),
                Value<String?> verifiedSiteId = const Value.absent(),
                Value<bool> hasConflict = const Value.absent(),
                Value<int> version = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ScopedResidentsCompanion(
                id: id,
                accountId: accountId,
                communityId: communityId,
                mode: mode,
                householdId: householdId,
                areaId: areaId,
                areaLabel: areaLabel,
                displayName: displayName,
                ageBand: ageBand,
                priorityBand: priorityBand,
                needCodesJson: needCodesJson,
                whereabouts: whereabouts,
                verifiedSiteId: verifiedSiteId,
                hasConflict: hasConflict,
                version: version,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String accountId,
                required String communityId,
                required String mode,
                required String householdId,
                required String areaId,
                required String areaLabel,
                required String displayName,
                Value<String?> ageBand = const Value.absent(),
                required String priorityBand,
                Value<String> needCodesJson = const Value.absent(),
                required String whereabouts,
                Value<String?> verifiedSiteId = const Value.absent(),
                Value<bool> hasConflict = const Value.absent(),
                required int version,
                Value<int> rowid = const Value.absent(),
              }) => ScopedResidentsCompanion.insert(
                id: id,
                accountId: accountId,
                communityId: communityId,
                mode: mode,
                householdId: householdId,
                areaId: areaId,
                areaLabel: areaLabel,
                displayName: displayName,
                ageBand: ageBand,
                priorityBand: priorityBand,
                needCodesJson: needCodesJson,
                whereabouts: whereabouts,
                verifiedSiteId: verifiedSiteId,
                hasConflict: hasConflict,
                version: version,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ScopedResidentsTable, ScopedResident>(table),
                  BaseReferences<
                    _$JagaDatabase,
                    $ScopedResidentsTable,
                    ScopedResident
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ScopedResidentsTableProcessedTableManager =
    ProcessedTableManager<
      _$JagaDatabase,
      $ScopedResidentsTable,
      ScopedResident,
      $$ScopedResidentsTableFilterComposer,
      $$ScopedResidentsTableOrderingComposer,
      $$ScopedResidentsTableAnnotationComposer,
      $$ScopedResidentsTableCreateCompanionBuilder,
      $$ScopedResidentsTableUpdateCompanionBuilder,
      (
        ScopedResident,
        BaseReferences<_$JagaDatabase, $ScopedResidentsTable, ScopedResident>,
      ),
      ScopedResident,
      PrefetchHooks Function()
    >;
typedef $$ScopedTasksTableCreateCompanionBuilder =
    ScopedTasksCompanion Function({
      required String id,
      required String accountId,
      required String communityId,
      required String mode,
      required String kind,
      required String subjectKind,
      required String subjectId,
      required String subjectLabel,
      required String status,
      Value<String?> requestId,
      required int version,
      Value<int> rowid,
    });
typedef $$ScopedTasksTableUpdateCompanionBuilder =
    ScopedTasksCompanion Function({
      Value<String> id,
      Value<String> accountId,
      Value<String> communityId,
      Value<String> mode,
      Value<String> kind,
      Value<String> subjectKind,
      Value<String> subjectId,
      Value<String> subjectLabel,
      Value<String> status,
      Value<String?> requestId,
      Value<int> version,
      Value<int> rowid,
    });

class $$ScopedTasksTableFilterComposer
    extends Composer<_$JagaDatabase, $ScopedTasksTable> {
  $$ScopedTasksTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get communityId => $composableBuilder(
    column: $table.communityId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mode => $composableBuilder(
    column: $table.mode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get subjectKind => $composableBuilder(
    column: $table.subjectKind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get subjectId => $composableBuilder(
    column: $table.subjectId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get subjectLabel => $composableBuilder(
    column: $table.subjectLabel,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get requestId => $composableBuilder(
    column: $table.requestId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ScopedTasksTableOrderingComposer
    extends Composer<_$JagaDatabase, $ScopedTasksTable> {
  $$ScopedTasksTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get communityId => $composableBuilder(
    column: $table.communityId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mode => $composableBuilder(
    column: $table.mode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get subjectKind => $composableBuilder(
    column: $table.subjectKind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get subjectId => $composableBuilder(
    column: $table.subjectId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get subjectLabel => $composableBuilder(
    column: $table.subjectLabel,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get requestId => $composableBuilder(
    column: $table.requestId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ScopedTasksTableAnnotationComposer
    extends Composer<_$JagaDatabase, $ScopedTasksTable> {
  $$ScopedTasksTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get accountId =>
      $composableBuilder(column: $table.accountId, builder: (column) => column);

  GeneratedColumn<String> get communityId => $composableBuilder(
    column: $table.communityId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get mode =>
      $composableBuilder(column: $table.mode, builder: (column) => column);

  GeneratedColumn<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<String> get subjectKind => $composableBuilder(
    column: $table.subjectKind,
    builder: (column) => column,
  );

  GeneratedColumn<String> get subjectId =>
      $composableBuilder(column: $table.subjectId, builder: (column) => column);

  GeneratedColumn<String> get subjectLabel => $composableBuilder(
    column: $table.subjectLabel,
    builder: (column) => column,
  );

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

  GeneratedColumn<String> get requestId =>
      $composableBuilder(column: $table.requestId, builder: (column) => column);

  GeneratedColumn<int> get version =>
      $composableBuilder(column: $table.version, builder: (column) => column);
}

class $$ScopedTasksTableTableManager
    extends
        RootTableManager<
          _$JagaDatabase,
          $ScopedTasksTable,
          ScopedTask,
          $$ScopedTasksTableFilterComposer,
          $$ScopedTasksTableOrderingComposer,
          $$ScopedTasksTableAnnotationComposer,
          $$ScopedTasksTableCreateCompanionBuilder,
          $$ScopedTasksTableUpdateCompanionBuilder,
          (
            ScopedTask,
            BaseReferences<_$JagaDatabase, $ScopedTasksTable, ScopedTask>,
          ),
          ScopedTask,
          PrefetchHooks Function()
        > {
  $$ScopedTasksTableTableManager(_$JagaDatabase db, $ScopedTasksTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ScopedTasksTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ScopedTasksTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ScopedTasksTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> accountId = const Value.absent(),
                Value<String> communityId = const Value.absent(),
                Value<String> mode = const Value.absent(),
                Value<String> kind = const Value.absent(),
                Value<String> subjectKind = const Value.absent(),
                Value<String> subjectId = const Value.absent(),
                Value<String> subjectLabel = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<String?> requestId = const Value.absent(),
                Value<int> version = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ScopedTasksCompanion(
                id: id,
                accountId: accountId,
                communityId: communityId,
                mode: mode,
                kind: kind,
                subjectKind: subjectKind,
                subjectId: subjectId,
                subjectLabel: subjectLabel,
                status: status,
                requestId: requestId,
                version: version,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String accountId,
                required String communityId,
                required String mode,
                required String kind,
                required String subjectKind,
                required String subjectId,
                required String subjectLabel,
                required String status,
                Value<String?> requestId = const Value.absent(),
                required int version,
                Value<int> rowid = const Value.absent(),
              }) => ScopedTasksCompanion.insert(
                id: id,
                accountId: accountId,
                communityId: communityId,
                mode: mode,
                kind: kind,
                subjectKind: subjectKind,
                subjectId: subjectId,
                subjectLabel: subjectLabel,
                status: status,
                requestId: requestId,
                version: version,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ScopedTasksTable, ScopedTask>(table),
                  BaseReferences<_$JagaDatabase, $ScopedTasksTable, ScopedTask>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ScopedTasksTableProcessedTableManager =
    ProcessedTableManager<
      _$JagaDatabase,
      $ScopedTasksTable,
      ScopedTask,
      $$ScopedTasksTableFilterComposer,
      $$ScopedTasksTableOrderingComposer,
      $$ScopedTasksTableAnnotationComposer,
      $$ScopedTasksTableCreateCompanionBuilder,
      $$ScopedTasksTableUpdateCompanionBuilder,
      (
        ScopedTask,
        BaseReferences<_$JagaDatabase, $ScopedTasksTable, ScopedTask>,
      ),
      ScopedTask,
      PrefetchHooks Function()
    >;
typedef $$ScopedHelpRequestsTableCreateCompanionBuilder =
    ScopedHelpRequestsCompanion Function({
      required String id,
      required String accountId,
      required String communityId,
      required String mode,
      required String subjectKind,
      required String subjectId,
      required String subjectLabel,
      required String category,
      required String status,
      required int version,
      Value<int> rowid,
    });
typedef $$ScopedHelpRequestsTableUpdateCompanionBuilder =
    ScopedHelpRequestsCompanion Function({
      Value<String> id,
      Value<String> accountId,
      Value<String> communityId,
      Value<String> mode,
      Value<String> subjectKind,
      Value<String> subjectId,
      Value<String> subjectLabel,
      Value<String> category,
      Value<String> status,
      Value<int> version,
      Value<int> rowid,
    });

class $$ScopedHelpRequestsTableFilterComposer
    extends Composer<_$JagaDatabase, $ScopedHelpRequestsTable> {
  $$ScopedHelpRequestsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get communityId => $composableBuilder(
    column: $table.communityId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mode => $composableBuilder(
    column: $table.mode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get subjectKind => $composableBuilder(
    column: $table.subjectKind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get subjectId => $composableBuilder(
    column: $table.subjectId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get subjectLabel => $composableBuilder(
    column: $table.subjectLabel,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get category => $composableBuilder(
    column: $table.category,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ScopedHelpRequestsTableOrderingComposer
    extends Composer<_$JagaDatabase, $ScopedHelpRequestsTable> {
  $$ScopedHelpRequestsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get communityId => $composableBuilder(
    column: $table.communityId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mode => $composableBuilder(
    column: $table.mode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get subjectKind => $composableBuilder(
    column: $table.subjectKind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get subjectId => $composableBuilder(
    column: $table.subjectId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get subjectLabel => $composableBuilder(
    column: $table.subjectLabel,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get category => $composableBuilder(
    column: $table.category,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ScopedHelpRequestsTableAnnotationComposer
    extends Composer<_$JagaDatabase, $ScopedHelpRequestsTable> {
  $$ScopedHelpRequestsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get accountId =>
      $composableBuilder(column: $table.accountId, builder: (column) => column);

  GeneratedColumn<String> get communityId => $composableBuilder(
    column: $table.communityId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get mode =>
      $composableBuilder(column: $table.mode, builder: (column) => column);

  GeneratedColumn<String> get subjectKind => $composableBuilder(
    column: $table.subjectKind,
    builder: (column) => column,
  );

  GeneratedColumn<String> get subjectId =>
      $composableBuilder(column: $table.subjectId, builder: (column) => column);

  GeneratedColumn<String> get subjectLabel => $composableBuilder(
    column: $table.subjectLabel,
    builder: (column) => column,
  );

  GeneratedColumn<String> get category =>
      $composableBuilder(column: $table.category, builder: (column) => column);

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

  GeneratedColumn<int> get version =>
      $composableBuilder(column: $table.version, builder: (column) => column);
}

class $$ScopedHelpRequestsTableTableManager
    extends
        RootTableManager<
          _$JagaDatabase,
          $ScopedHelpRequestsTable,
          ScopedHelpRequest,
          $$ScopedHelpRequestsTableFilterComposer,
          $$ScopedHelpRequestsTableOrderingComposer,
          $$ScopedHelpRequestsTableAnnotationComposer,
          $$ScopedHelpRequestsTableCreateCompanionBuilder,
          $$ScopedHelpRequestsTableUpdateCompanionBuilder,
          (
            ScopedHelpRequest,
            BaseReferences<
              _$JagaDatabase,
              $ScopedHelpRequestsTable,
              ScopedHelpRequest
            >,
          ),
          ScopedHelpRequest,
          PrefetchHooks Function()
        > {
  $$ScopedHelpRequestsTableTableManager(
    _$JagaDatabase db,
    $ScopedHelpRequestsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ScopedHelpRequestsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ScopedHelpRequestsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ScopedHelpRequestsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> accountId = const Value.absent(),
                Value<String> communityId = const Value.absent(),
                Value<String> mode = const Value.absent(),
                Value<String> subjectKind = const Value.absent(),
                Value<String> subjectId = const Value.absent(),
                Value<String> subjectLabel = const Value.absent(),
                Value<String> category = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<int> version = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ScopedHelpRequestsCompanion(
                id: id,
                accountId: accountId,
                communityId: communityId,
                mode: mode,
                subjectKind: subjectKind,
                subjectId: subjectId,
                subjectLabel: subjectLabel,
                category: category,
                status: status,
                version: version,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String accountId,
                required String communityId,
                required String mode,
                required String subjectKind,
                required String subjectId,
                required String subjectLabel,
                required String category,
                required String status,
                required int version,
                Value<int> rowid = const Value.absent(),
              }) => ScopedHelpRequestsCompanion.insert(
                id: id,
                accountId: accountId,
                communityId: communityId,
                mode: mode,
                subjectKind: subjectKind,
                subjectId: subjectId,
                subjectLabel: subjectLabel,
                category: category,
                status: status,
                version: version,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ScopedHelpRequestsTable, ScopedHelpRequest>(
                    table,
                  ),
                  BaseReferences<
                    _$JagaDatabase,
                    $ScopedHelpRequestsTable,
                    ScopedHelpRequest
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ScopedHelpRequestsTableProcessedTableManager =
    ProcessedTableManager<
      _$JagaDatabase,
      $ScopedHelpRequestsTable,
      ScopedHelpRequest,
      $$ScopedHelpRequestsTableFilterComposer,
      $$ScopedHelpRequestsTableOrderingComposer,
      $$ScopedHelpRequestsTableAnnotationComposer,
      $$ScopedHelpRequestsTableCreateCompanionBuilder,
      $$ScopedHelpRequestsTableUpdateCompanionBuilder,
      (
        ScopedHelpRequest,
        BaseReferences<
          _$JagaDatabase,
          $ScopedHelpRequestsTable,
          ScopedHelpRequest
        >,
      ),
      ScopedHelpRequest,
      PrefetchHooks Function()
    >;
typedef $$OutboxEventsTableCreateCompanionBuilder =
    OutboxEventsCompanion Function({
      required String eventId,
      required String accountId,
      required String communityId,
      required String mode,
      required String type,
      required String subjectKind,
      required String subjectId,
      required String actorId,
      required String deviceId,
      required String keyId,
      required String leaseId,
      required String origin,
      Value<String?> originDataMode,
      Value<int?> originScopeEpoch,
      required Uint8List canonicalBodyBytes,
      required Uint8List signatureBytes,
      required String bodySha256Hex,
      required String status,
      Value<int> retryCount,
      Value<DateTime?> nextRetryAtUtc,
      Value<String?> errorCode,
      Value<DateTime?> lastAttemptAtUtc,
      Value<String?> dependencyEventId,
      required DateTime localCreatedAtUtc,
      Value<int> rowid,
    });
typedef $$OutboxEventsTableUpdateCompanionBuilder =
    OutboxEventsCompanion Function({
      Value<String> eventId,
      Value<String> accountId,
      Value<String> communityId,
      Value<String> mode,
      Value<String> type,
      Value<String> subjectKind,
      Value<String> subjectId,
      Value<String> actorId,
      Value<String> deviceId,
      Value<String> keyId,
      Value<String> leaseId,
      Value<String> origin,
      Value<String?> originDataMode,
      Value<int?> originScopeEpoch,
      Value<Uint8List> canonicalBodyBytes,
      Value<Uint8List> signatureBytes,
      Value<String> bodySha256Hex,
      Value<String> status,
      Value<int> retryCount,
      Value<DateTime?> nextRetryAtUtc,
      Value<String?> errorCode,
      Value<DateTime?> lastAttemptAtUtc,
      Value<String?> dependencyEventId,
      Value<DateTime> localCreatedAtUtc,
      Value<int> rowid,
    });

class $$OutboxEventsTableFilterComposer
    extends Composer<_$JagaDatabase, $OutboxEventsTable> {
  $$OutboxEventsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get eventId => $composableBuilder(
    column: $table.eventId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get communityId => $composableBuilder(
    column: $table.communityId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mode => $composableBuilder(
    column: $table.mode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get type => $composableBuilder(
    column: $table.type,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get subjectKind => $composableBuilder(
    column: $table.subjectKind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get subjectId => $composableBuilder(
    column: $table.subjectId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get actorId => $composableBuilder(
    column: $table.actorId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get deviceId => $composableBuilder(
    column: $table.deviceId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get keyId => $composableBuilder(
    column: $table.keyId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get leaseId => $composableBuilder(
    column: $table.leaseId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get origin => $composableBuilder(
    column: $table.origin,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get originDataMode => $composableBuilder(
    column: $table.originDataMode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get originScopeEpoch => $composableBuilder(
    column: $table.originScopeEpoch,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<Uint8List> get canonicalBodyBytes => $composableBuilder(
    column: $table.canonicalBodyBytes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<Uint8List> get signatureBytes => $composableBuilder(
    column: $table.signatureBytes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get bodySha256Hex => $composableBuilder(
    column: $table.bodySha256Hex,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get retryCount => $composableBuilder(
    column: $table.retryCount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get nextRetryAtUtc => $composableBuilder(
    column: $table.nextRetryAtUtc,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get errorCode => $composableBuilder(
    column: $table.errorCode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get lastAttemptAtUtc => $composableBuilder(
    column: $table.lastAttemptAtUtc,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get dependencyEventId => $composableBuilder(
    column: $table.dependencyEventId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get localCreatedAtUtc => $composableBuilder(
    column: $table.localCreatedAtUtc,
    builder: (column) => ColumnFilters(column),
  );
}

class $$OutboxEventsTableOrderingComposer
    extends Composer<_$JagaDatabase, $OutboxEventsTable> {
  $$OutboxEventsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get eventId => $composableBuilder(
    column: $table.eventId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get communityId => $composableBuilder(
    column: $table.communityId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mode => $composableBuilder(
    column: $table.mode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get type => $composableBuilder(
    column: $table.type,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get subjectKind => $composableBuilder(
    column: $table.subjectKind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get subjectId => $composableBuilder(
    column: $table.subjectId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get actorId => $composableBuilder(
    column: $table.actorId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get deviceId => $composableBuilder(
    column: $table.deviceId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get keyId => $composableBuilder(
    column: $table.keyId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get leaseId => $composableBuilder(
    column: $table.leaseId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get origin => $composableBuilder(
    column: $table.origin,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get originDataMode => $composableBuilder(
    column: $table.originDataMode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get originScopeEpoch => $composableBuilder(
    column: $table.originScopeEpoch,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<Uint8List> get canonicalBodyBytes => $composableBuilder(
    column: $table.canonicalBodyBytes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<Uint8List> get signatureBytes => $composableBuilder(
    column: $table.signatureBytes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get bodySha256Hex => $composableBuilder(
    column: $table.bodySha256Hex,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get retryCount => $composableBuilder(
    column: $table.retryCount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get nextRetryAtUtc => $composableBuilder(
    column: $table.nextRetryAtUtc,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get errorCode => $composableBuilder(
    column: $table.errorCode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get lastAttemptAtUtc => $composableBuilder(
    column: $table.lastAttemptAtUtc,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get dependencyEventId => $composableBuilder(
    column: $table.dependencyEventId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get localCreatedAtUtc => $composableBuilder(
    column: $table.localCreatedAtUtc,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$OutboxEventsTableAnnotationComposer
    extends Composer<_$JagaDatabase, $OutboxEventsTable> {
  $$OutboxEventsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get eventId =>
      $composableBuilder(column: $table.eventId, builder: (column) => column);

  GeneratedColumn<String> get accountId =>
      $composableBuilder(column: $table.accountId, builder: (column) => column);

  GeneratedColumn<String> get communityId => $composableBuilder(
    column: $table.communityId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get mode =>
      $composableBuilder(column: $table.mode, builder: (column) => column);

  GeneratedColumn<String> get type =>
      $composableBuilder(column: $table.type, builder: (column) => column);

  GeneratedColumn<String> get subjectKind => $composableBuilder(
    column: $table.subjectKind,
    builder: (column) => column,
  );

  GeneratedColumn<String> get subjectId =>
      $composableBuilder(column: $table.subjectId, builder: (column) => column);

  GeneratedColumn<String> get actorId =>
      $composableBuilder(column: $table.actorId, builder: (column) => column);

  GeneratedColumn<String> get deviceId =>
      $composableBuilder(column: $table.deviceId, builder: (column) => column);

  GeneratedColumn<String> get keyId =>
      $composableBuilder(column: $table.keyId, builder: (column) => column);

  GeneratedColumn<String> get leaseId =>
      $composableBuilder(column: $table.leaseId, builder: (column) => column);

  GeneratedColumn<String> get origin =>
      $composableBuilder(column: $table.origin, builder: (column) => column);

  GeneratedColumn<String> get originDataMode => $composableBuilder(
    column: $table.originDataMode,
    builder: (column) => column,
  );

  GeneratedColumn<int> get originScopeEpoch => $composableBuilder(
    column: $table.originScopeEpoch,
    builder: (column) => column,
  );

  GeneratedColumn<Uint8List> get canonicalBodyBytes => $composableBuilder(
    column: $table.canonicalBodyBytes,
    builder: (column) => column,
  );

  GeneratedColumn<Uint8List> get signatureBytes => $composableBuilder(
    column: $table.signatureBytes,
    builder: (column) => column,
  );

  GeneratedColumn<String> get bodySha256Hex => $composableBuilder(
    column: $table.bodySha256Hex,
    builder: (column) => column,
  );

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

  GeneratedColumn<int> get retryCount => $composableBuilder(
    column: $table.retryCount,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get nextRetryAtUtc => $composableBuilder(
    column: $table.nextRetryAtUtc,
    builder: (column) => column,
  );

  GeneratedColumn<String> get errorCode =>
      $composableBuilder(column: $table.errorCode, builder: (column) => column);

  GeneratedColumn<DateTime> get lastAttemptAtUtc => $composableBuilder(
    column: $table.lastAttemptAtUtc,
    builder: (column) => column,
  );

  GeneratedColumn<String> get dependencyEventId => $composableBuilder(
    column: $table.dependencyEventId,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get localCreatedAtUtc => $composableBuilder(
    column: $table.localCreatedAtUtc,
    builder: (column) => column,
  );
}

class $$OutboxEventsTableTableManager
    extends
        RootTableManager<
          _$JagaDatabase,
          $OutboxEventsTable,
          OutboxEvent,
          $$OutboxEventsTableFilterComposer,
          $$OutboxEventsTableOrderingComposer,
          $$OutboxEventsTableAnnotationComposer,
          $$OutboxEventsTableCreateCompanionBuilder,
          $$OutboxEventsTableUpdateCompanionBuilder,
          (
            OutboxEvent,
            BaseReferences<_$JagaDatabase, $OutboxEventsTable, OutboxEvent>,
          ),
          OutboxEvent,
          PrefetchHooks Function()
        > {
  $$OutboxEventsTableTableManager(_$JagaDatabase db, $OutboxEventsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$OutboxEventsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$OutboxEventsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$OutboxEventsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> eventId = const Value.absent(),
                Value<String> accountId = const Value.absent(),
                Value<String> communityId = const Value.absent(),
                Value<String> mode = const Value.absent(),
                Value<String> type = const Value.absent(),
                Value<String> subjectKind = const Value.absent(),
                Value<String> subjectId = const Value.absent(),
                Value<String> actorId = const Value.absent(),
                Value<String> deviceId = const Value.absent(),
                Value<String> keyId = const Value.absent(),
                Value<String> leaseId = const Value.absent(),
                Value<String> origin = const Value.absent(),
                Value<String?> originDataMode = const Value.absent(),
                Value<int?> originScopeEpoch = const Value.absent(),
                Value<Uint8List> canonicalBodyBytes = const Value.absent(),
                Value<Uint8List> signatureBytes = const Value.absent(),
                Value<String> bodySha256Hex = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<int> retryCount = const Value.absent(),
                Value<DateTime?> nextRetryAtUtc = const Value.absent(),
                Value<String?> errorCode = const Value.absent(),
                Value<DateTime?> lastAttemptAtUtc = const Value.absent(),
                Value<String?> dependencyEventId = const Value.absent(),
                Value<DateTime> localCreatedAtUtc = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => OutboxEventsCompanion(
                eventId: eventId,
                accountId: accountId,
                communityId: communityId,
                mode: mode,
                type: type,
                subjectKind: subjectKind,
                subjectId: subjectId,
                actorId: actorId,
                deviceId: deviceId,
                keyId: keyId,
                leaseId: leaseId,
                origin: origin,
                originDataMode: originDataMode,
                originScopeEpoch: originScopeEpoch,
                canonicalBodyBytes: canonicalBodyBytes,
                signatureBytes: signatureBytes,
                bodySha256Hex: bodySha256Hex,
                status: status,
                retryCount: retryCount,
                nextRetryAtUtc: nextRetryAtUtc,
                errorCode: errorCode,
                lastAttemptAtUtc: lastAttemptAtUtc,
                dependencyEventId: dependencyEventId,
                localCreatedAtUtc: localCreatedAtUtc,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String eventId,
                required String accountId,
                required String communityId,
                required String mode,
                required String type,
                required String subjectKind,
                required String subjectId,
                required String actorId,
                required String deviceId,
                required String keyId,
                required String leaseId,
                required String origin,
                Value<String?> originDataMode = const Value.absent(),
                Value<int?> originScopeEpoch = const Value.absent(),
                required Uint8List canonicalBodyBytes,
                required Uint8List signatureBytes,
                required String bodySha256Hex,
                required String status,
                Value<int> retryCount = const Value.absent(),
                Value<DateTime?> nextRetryAtUtc = const Value.absent(),
                Value<String?> errorCode = const Value.absent(),
                Value<DateTime?> lastAttemptAtUtc = const Value.absent(),
                Value<String?> dependencyEventId = const Value.absent(),
                required DateTime localCreatedAtUtc,
                Value<int> rowid = const Value.absent(),
              }) => OutboxEventsCompanion.insert(
                eventId: eventId,
                accountId: accountId,
                communityId: communityId,
                mode: mode,
                type: type,
                subjectKind: subjectKind,
                subjectId: subjectId,
                actorId: actorId,
                deviceId: deviceId,
                keyId: keyId,
                leaseId: leaseId,
                origin: origin,
                originDataMode: originDataMode,
                originScopeEpoch: originScopeEpoch,
                canonicalBodyBytes: canonicalBodyBytes,
                signatureBytes: signatureBytes,
                bodySha256Hex: bodySha256Hex,
                status: status,
                retryCount: retryCount,
                nextRetryAtUtc: nextRetryAtUtc,
                errorCode: errorCode,
                lastAttemptAtUtc: lastAttemptAtUtc,
                dependencyEventId: dependencyEventId,
                localCreatedAtUtc: localCreatedAtUtc,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$OutboxEventsTable, OutboxEvent>(table),
                  BaseReferences<
                    _$JagaDatabase,
                    $OutboxEventsTable,
                    OutboxEvent
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$OutboxEventsTableProcessedTableManager =
    ProcessedTableManager<
      _$JagaDatabase,
      $OutboxEventsTable,
      OutboxEvent,
      $$OutboxEventsTableFilterComposer,
      $$OutboxEventsTableOrderingComposer,
      $$OutboxEventsTableAnnotationComposer,
      $$OutboxEventsTableCreateCompanionBuilder,
      $$OutboxEventsTableUpdateCompanionBuilder,
      (
        OutboxEvent,
        BaseReferences<_$JagaDatabase, $OutboxEventsTable, OutboxEvent>,
      ),
      OutboxEvent,
      PrefetchHooks Function()
    >;
typedef $$EventReceiptsTableCreateCompanionBuilder =
    EventReceiptsCompanion Function({
      required String eventId,
      required String bodySha256Hex,
      required String result,
      required bool applied,
      required String code,
      required DateTime serverReceivedAtUtc,
      Value<int?> changeSeq,
      Value<int?> resourceVersion,
      Value<int> rowid,
    });
typedef $$EventReceiptsTableUpdateCompanionBuilder =
    EventReceiptsCompanion Function({
      Value<String> eventId,
      Value<String> bodySha256Hex,
      Value<String> result,
      Value<bool> applied,
      Value<String> code,
      Value<DateTime> serverReceivedAtUtc,
      Value<int?> changeSeq,
      Value<int?> resourceVersion,
      Value<int> rowid,
    });

class $$EventReceiptsTableFilterComposer
    extends Composer<_$JagaDatabase, $EventReceiptsTable> {
  $$EventReceiptsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get eventId => $composableBuilder(
    column: $table.eventId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get bodySha256Hex => $composableBuilder(
    column: $table.bodySha256Hex,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get result => $composableBuilder(
    column: $table.result,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get applied => $composableBuilder(
    column: $table.applied,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get code => $composableBuilder(
    column: $table.code,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get serverReceivedAtUtc => $composableBuilder(
    column: $table.serverReceivedAtUtc,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get changeSeq => $composableBuilder(
    column: $table.changeSeq,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get resourceVersion => $composableBuilder(
    column: $table.resourceVersion,
    builder: (column) => ColumnFilters(column),
  );
}

class $$EventReceiptsTableOrderingComposer
    extends Composer<_$JagaDatabase, $EventReceiptsTable> {
  $$EventReceiptsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get eventId => $composableBuilder(
    column: $table.eventId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get bodySha256Hex => $composableBuilder(
    column: $table.bodySha256Hex,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get result => $composableBuilder(
    column: $table.result,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get applied => $composableBuilder(
    column: $table.applied,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get code => $composableBuilder(
    column: $table.code,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get serverReceivedAtUtc => $composableBuilder(
    column: $table.serverReceivedAtUtc,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get changeSeq => $composableBuilder(
    column: $table.changeSeq,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get resourceVersion => $composableBuilder(
    column: $table.resourceVersion,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$EventReceiptsTableAnnotationComposer
    extends Composer<_$JagaDatabase, $EventReceiptsTable> {
  $$EventReceiptsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get eventId =>
      $composableBuilder(column: $table.eventId, builder: (column) => column);

  GeneratedColumn<String> get bodySha256Hex => $composableBuilder(
    column: $table.bodySha256Hex,
    builder: (column) => column,
  );

  GeneratedColumn<String> get result =>
      $composableBuilder(column: $table.result, builder: (column) => column);

  GeneratedColumn<bool> get applied =>
      $composableBuilder(column: $table.applied, builder: (column) => column);

  GeneratedColumn<String> get code =>
      $composableBuilder(column: $table.code, builder: (column) => column);

  GeneratedColumn<DateTime> get serverReceivedAtUtc => $composableBuilder(
    column: $table.serverReceivedAtUtc,
    builder: (column) => column,
  );

  GeneratedColumn<int> get changeSeq =>
      $composableBuilder(column: $table.changeSeq, builder: (column) => column);

  GeneratedColumn<int> get resourceVersion => $composableBuilder(
    column: $table.resourceVersion,
    builder: (column) => column,
  );
}

class $$EventReceiptsTableTableManager
    extends
        RootTableManager<
          _$JagaDatabase,
          $EventReceiptsTable,
          EventReceipt,
          $$EventReceiptsTableFilterComposer,
          $$EventReceiptsTableOrderingComposer,
          $$EventReceiptsTableAnnotationComposer,
          $$EventReceiptsTableCreateCompanionBuilder,
          $$EventReceiptsTableUpdateCompanionBuilder,
          (
            EventReceipt,
            BaseReferences<_$JagaDatabase, $EventReceiptsTable, EventReceipt>,
          ),
          EventReceipt,
          PrefetchHooks Function()
        > {
  $$EventReceiptsTableTableManager(_$JagaDatabase db, $EventReceiptsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$EventReceiptsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$EventReceiptsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$EventReceiptsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> eventId = const Value.absent(),
                Value<String> bodySha256Hex = const Value.absent(),
                Value<String> result = const Value.absent(),
                Value<bool> applied = const Value.absent(),
                Value<String> code = const Value.absent(),
                Value<DateTime> serverReceivedAtUtc = const Value.absent(),
                Value<int?> changeSeq = const Value.absent(),
                Value<int?> resourceVersion = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => EventReceiptsCompanion(
                eventId: eventId,
                bodySha256Hex: bodySha256Hex,
                result: result,
                applied: applied,
                code: code,
                serverReceivedAtUtc: serverReceivedAtUtc,
                changeSeq: changeSeq,
                resourceVersion: resourceVersion,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String eventId,
                required String bodySha256Hex,
                required String result,
                required bool applied,
                required String code,
                required DateTime serverReceivedAtUtc,
                Value<int?> changeSeq = const Value.absent(),
                Value<int?> resourceVersion = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => EventReceiptsCompanion.insert(
                eventId: eventId,
                bodySha256Hex: bodySha256Hex,
                result: result,
                applied: applied,
                code: code,
                serverReceivedAtUtc: serverReceivedAtUtc,
                changeSeq: changeSeq,
                resourceVersion: resourceVersion,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$EventReceiptsTable, EventReceipt>(table),
                  BaseReferences<
                    _$JagaDatabase,
                    $EventReceiptsTable,
                    EventReceipt
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$EventReceiptsTableProcessedTableManager =
    ProcessedTableManager<
      _$JagaDatabase,
      $EventReceiptsTable,
      EventReceipt,
      $$EventReceiptsTableFilterComposer,
      $$EventReceiptsTableOrderingComposer,
      $$EventReceiptsTableAnnotationComposer,
      $$EventReceiptsTableCreateCompanionBuilder,
      $$EventReceiptsTableUpdateCompanionBuilder,
      (
        EventReceipt,
        BaseReferences<_$JagaDatabase, $EventReceiptsTable, EventReceipt>,
      ),
      EventReceipt,
      PrefetchHooks Function()
    >;
typedef $$LocalOverlaysTableCreateCompanionBuilder =
    LocalOverlaysCompanion Function({
      required String eventId,
      required String accountId,
      required String mode,
      required String entityKind,
      required String entityId,
      required String projectedStatus,
      Value<bool> awaitingPull,
      required DateTime createdAtUtc,
      Value<int> rowid,
    });
typedef $$LocalOverlaysTableUpdateCompanionBuilder =
    LocalOverlaysCompanion Function({
      Value<String> eventId,
      Value<String> accountId,
      Value<String> mode,
      Value<String> entityKind,
      Value<String> entityId,
      Value<String> projectedStatus,
      Value<bool> awaitingPull,
      Value<DateTime> createdAtUtc,
      Value<int> rowid,
    });

class $$LocalOverlaysTableFilterComposer
    extends Composer<_$JagaDatabase, $LocalOverlaysTable> {
  $$LocalOverlaysTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get eventId => $composableBuilder(
    column: $table.eventId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mode => $composableBuilder(
    column: $table.mode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get entityKind => $composableBuilder(
    column: $table.entityKind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get entityId => $composableBuilder(
    column: $table.entityId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get projectedStatus => $composableBuilder(
    column: $table.projectedStatus,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get awaitingPull => $composableBuilder(
    column: $table.awaitingPull,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAtUtc => $composableBuilder(
    column: $table.createdAtUtc,
    builder: (column) => ColumnFilters(column),
  );
}

class $$LocalOverlaysTableOrderingComposer
    extends Composer<_$JagaDatabase, $LocalOverlaysTable> {
  $$LocalOverlaysTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get eventId => $composableBuilder(
    column: $table.eventId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mode => $composableBuilder(
    column: $table.mode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get entityKind => $composableBuilder(
    column: $table.entityKind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get entityId => $composableBuilder(
    column: $table.entityId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get projectedStatus => $composableBuilder(
    column: $table.projectedStatus,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get awaitingPull => $composableBuilder(
    column: $table.awaitingPull,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAtUtc => $composableBuilder(
    column: $table.createdAtUtc,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$LocalOverlaysTableAnnotationComposer
    extends Composer<_$JagaDatabase, $LocalOverlaysTable> {
  $$LocalOverlaysTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get eventId =>
      $composableBuilder(column: $table.eventId, builder: (column) => column);

  GeneratedColumn<String> get accountId =>
      $composableBuilder(column: $table.accountId, builder: (column) => column);

  GeneratedColumn<String> get mode =>
      $composableBuilder(column: $table.mode, builder: (column) => column);

  GeneratedColumn<String> get entityKind => $composableBuilder(
    column: $table.entityKind,
    builder: (column) => column,
  );

  GeneratedColumn<String> get entityId =>
      $composableBuilder(column: $table.entityId, builder: (column) => column);

  GeneratedColumn<String> get projectedStatus => $composableBuilder(
    column: $table.projectedStatus,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get awaitingPull => $composableBuilder(
    column: $table.awaitingPull,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get createdAtUtc => $composableBuilder(
    column: $table.createdAtUtc,
    builder: (column) => column,
  );
}

class $$LocalOverlaysTableTableManager
    extends
        RootTableManager<
          _$JagaDatabase,
          $LocalOverlaysTable,
          LocalOverlay,
          $$LocalOverlaysTableFilterComposer,
          $$LocalOverlaysTableOrderingComposer,
          $$LocalOverlaysTableAnnotationComposer,
          $$LocalOverlaysTableCreateCompanionBuilder,
          $$LocalOverlaysTableUpdateCompanionBuilder,
          (
            LocalOverlay,
            BaseReferences<_$JagaDatabase, $LocalOverlaysTable, LocalOverlay>,
          ),
          LocalOverlay,
          PrefetchHooks Function()
        > {
  $$LocalOverlaysTableTableManager(_$JagaDatabase db, $LocalOverlaysTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LocalOverlaysTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LocalOverlaysTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$LocalOverlaysTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> eventId = const Value.absent(),
                Value<String> accountId = const Value.absent(),
                Value<String> mode = const Value.absent(),
                Value<String> entityKind = const Value.absent(),
                Value<String> entityId = const Value.absent(),
                Value<String> projectedStatus = const Value.absent(),
                Value<bool> awaitingPull = const Value.absent(),
                Value<DateTime> createdAtUtc = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalOverlaysCompanion(
                eventId: eventId,
                accountId: accountId,
                mode: mode,
                entityKind: entityKind,
                entityId: entityId,
                projectedStatus: projectedStatus,
                awaitingPull: awaitingPull,
                createdAtUtc: createdAtUtc,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String eventId,
                required String accountId,
                required String mode,
                required String entityKind,
                required String entityId,
                required String projectedStatus,
                Value<bool> awaitingPull = const Value.absent(),
                required DateTime createdAtUtc,
                Value<int> rowid = const Value.absent(),
              }) => LocalOverlaysCompanion.insert(
                eventId: eventId,
                accountId: accountId,
                mode: mode,
                entityKind: entityKind,
                entityId: entityId,
                projectedStatus: projectedStatus,
                awaitingPull: awaitingPull,
                createdAtUtc: createdAtUtc,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$LocalOverlaysTable, LocalOverlay>(table),
                  BaseReferences<
                    _$JagaDatabase,
                    $LocalOverlaysTable,
                    LocalOverlay
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$LocalOverlaysTableProcessedTableManager =
    ProcessedTableManager<
      _$JagaDatabase,
      $LocalOverlaysTable,
      LocalOverlay,
      $$LocalOverlaysTableFilterComposer,
      $$LocalOverlaysTableOrderingComposer,
      $$LocalOverlaysTableAnnotationComposer,
      $$LocalOverlaysTableCreateCompanionBuilder,
      $$LocalOverlaysTableUpdateCompanionBuilder,
      (
        LocalOverlay,
        BaseReferences<_$JagaDatabase, $LocalOverlaysTable, LocalOverlay>,
      ),
      LocalOverlay,
      PrefetchHooks Function()
    >;
typedef $$TrustRostersTableCreateCompanionBuilder =
    TrustRostersCompanion Function({
      required String accountId,
      required String keyId,
      required String communityId,
      required String deviceId,
      required String actorId,
      required String role,
      required String publicKeyB64,
      required DateTime leaseExpiresAtUtc,
      required int rosterVersion,
      Value<int> rowid,
    });
typedef $$TrustRostersTableUpdateCompanionBuilder =
    TrustRostersCompanion Function({
      Value<String> accountId,
      Value<String> keyId,
      Value<String> communityId,
      Value<String> deviceId,
      Value<String> actorId,
      Value<String> role,
      Value<String> publicKeyB64,
      Value<DateTime> leaseExpiresAtUtc,
      Value<int> rosterVersion,
      Value<int> rowid,
    });

class $$TrustRostersTableFilterComposer
    extends Composer<_$JagaDatabase, $TrustRostersTable> {
  $$TrustRostersTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get keyId => $composableBuilder(
    column: $table.keyId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get communityId => $composableBuilder(
    column: $table.communityId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get deviceId => $composableBuilder(
    column: $table.deviceId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get actorId => $composableBuilder(
    column: $table.actorId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get role => $composableBuilder(
    column: $table.role,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get publicKeyB64 => $composableBuilder(
    column: $table.publicKeyB64,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get leaseExpiresAtUtc => $composableBuilder(
    column: $table.leaseExpiresAtUtc,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get rosterVersion => $composableBuilder(
    column: $table.rosterVersion,
    builder: (column) => ColumnFilters(column),
  );
}

class $$TrustRostersTableOrderingComposer
    extends Composer<_$JagaDatabase, $TrustRostersTable> {
  $$TrustRostersTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get keyId => $composableBuilder(
    column: $table.keyId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get communityId => $composableBuilder(
    column: $table.communityId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get deviceId => $composableBuilder(
    column: $table.deviceId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get actorId => $composableBuilder(
    column: $table.actorId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get role => $composableBuilder(
    column: $table.role,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get publicKeyB64 => $composableBuilder(
    column: $table.publicKeyB64,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get leaseExpiresAtUtc => $composableBuilder(
    column: $table.leaseExpiresAtUtc,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get rosterVersion => $composableBuilder(
    column: $table.rosterVersion,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$TrustRostersTableAnnotationComposer
    extends Composer<_$JagaDatabase, $TrustRostersTable> {
  $$TrustRostersTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get accountId =>
      $composableBuilder(column: $table.accountId, builder: (column) => column);

  GeneratedColumn<String> get keyId =>
      $composableBuilder(column: $table.keyId, builder: (column) => column);

  GeneratedColumn<String> get communityId => $composableBuilder(
    column: $table.communityId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get deviceId =>
      $composableBuilder(column: $table.deviceId, builder: (column) => column);

  GeneratedColumn<String> get actorId =>
      $composableBuilder(column: $table.actorId, builder: (column) => column);

  GeneratedColumn<String> get role =>
      $composableBuilder(column: $table.role, builder: (column) => column);

  GeneratedColumn<String> get publicKeyB64 => $composableBuilder(
    column: $table.publicKeyB64,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get leaseExpiresAtUtc => $composableBuilder(
    column: $table.leaseExpiresAtUtc,
    builder: (column) => column,
  );

  GeneratedColumn<int> get rosterVersion => $composableBuilder(
    column: $table.rosterVersion,
    builder: (column) => column,
  );
}

class $$TrustRostersTableTableManager
    extends
        RootTableManager<
          _$JagaDatabase,
          $TrustRostersTable,
          TrustRoster,
          $$TrustRostersTableFilterComposer,
          $$TrustRostersTableOrderingComposer,
          $$TrustRostersTableAnnotationComposer,
          $$TrustRostersTableCreateCompanionBuilder,
          $$TrustRostersTableUpdateCompanionBuilder,
          (
            TrustRoster,
            BaseReferences<_$JagaDatabase, $TrustRostersTable, TrustRoster>,
          ),
          TrustRoster,
          PrefetchHooks Function()
        > {
  $$TrustRostersTableTableManager(_$JagaDatabase db, $TrustRostersTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$TrustRostersTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$TrustRostersTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$TrustRostersTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> accountId = const Value.absent(),
                Value<String> keyId = const Value.absent(),
                Value<String> communityId = const Value.absent(),
                Value<String> deviceId = const Value.absent(),
                Value<String> actorId = const Value.absent(),
                Value<String> role = const Value.absent(),
                Value<String> publicKeyB64 = const Value.absent(),
                Value<DateTime> leaseExpiresAtUtc = const Value.absent(),
                Value<int> rosterVersion = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => TrustRostersCompanion(
                accountId: accountId,
                keyId: keyId,
                communityId: communityId,
                deviceId: deviceId,
                actorId: actorId,
                role: role,
                publicKeyB64: publicKeyB64,
                leaseExpiresAtUtc: leaseExpiresAtUtc,
                rosterVersion: rosterVersion,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String accountId,
                required String keyId,
                required String communityId,
                required String deviceId,
                required String actorId,
                required String role,
                required String publicKeyB64,
                required DateTime leaseExpiresAtUtc,
                required int rosterVersion,
                Value<int> rowid = const Value.absent(),
              }) => TrustRostersCompanion.insert(
                accountId: accountId,
                keyId: keyId,
                communityId: communityId,
                deviceId: deviceId,
                actorId: actorId,
                role: role,
                publicKeyB64: publicKeyB64,
                leaseExpiresAtUtc: leaseExpiresAtUtc,
                rosterVersion: rosterVersion,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$TrustRostersTable, TrustRoster>(table),
                  BaseReferences<
                    _$JagaDatabase,
                    $TrustRostersTable,
                    TrustRoster
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$TrustRostersTableProcessedTableManager =
    ProcessedTableManager<
      _$JagaDatabase,
      $TrustRostersTable,
      TrustRoster,
      $$TrustRostersTableFilterComposer,
      $$TrustRostersTableOrderingComposer,
      $$TrustRostersTableAnnotationComposer,
      $$TrustRostersTableCreateCompanionBuilder,
      $$TrustRostersTableUpdateCompanionBuilder,
      (
        TrustRoster,
        BaseReferences<_$JagaDatabase, $TrustRostersTable, TrustRoster>,
      ),
      TrustRoster,
      PrefetchHooks Function()
    >;
typedef $$SyncMetasTableCreateCompanionBuilder =
    SyncMetasCompanion Function({
      required String accountId,
      required String communityId,
      Value<String> mode,
      Value<int> scopeEpoch,
      Value<String?> cursor,
      Value<DateTime?> lastPushSuccessUtc,
      Value<DateTime?> lastPullSuccessUtc,
      Value<DateTime?> serverTimeAnchorUtc,
      Value<int?> monotonicAnchorMs,
      Value<int> rowid,
    });
typedef $$SyncMetasTableUpdateCompanionBuilder =
    SyncMetasCompanion Function({
      Value<String> accountId,
      Value<String> communityId,
      Value<String> mode,
      Value<int> scopeEpoch,
      Value<String?> cursor,
      Value<DateTime?> lastPushSuccessUtc,
      Value<DateTime?> lastPullSuccessUtc,
      Value<DateTime?> serverTimeAnchorUtc,
      Value<int?> monotonicAnchorMs,
      Value<int> rowid,
    });

class $$SyncMetasTableFilterComposer
    extends Composer<_$JagaDatabase, $SyncMetasTable> {
  $$SyncMetasTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get communityId => $composableBuilder(
    column: $table.communityId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mode => $composableBuilder(
    column: $table.mode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get scopeEpoch => $composableBuilder(
    column: $table.scopeEpoch,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get cursor => $composableBuilder(
    column: $table.cursor,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get lastPushSuccessUtc => $composableBuilder(
    column: $table.lastPushSuccessUtc,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get lastPullSuccessUtc => $composableBuilder(
    column: $table.lastPullSuccessUtc,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get serverTimeAnchorUtc => $composableBuilder(
    column: $table.serverTimeAnchorUtc,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get monotonicAnchorMs => $composableBuilder(
    column: $table.monotonicAnchorMs,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SyncMetasTableOrderingComposer
    extends Composer<_$JagaDatabase, $SyncMetasTable> {
  $$SyncMetasTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get communityId => $composableBuilder(
    column: $table.communityId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mode => $composableBuilder(
    column: $table.mode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get scopeEpoch => $composableBuilder(
    column: $table.scopeEpoch,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get cursor => $composableBuilder(
    column: $table.cursor,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get lastPushSuccessUtc => $composableBuilder(
    column: $table.lastPushSuccessUtc,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get lastPullSuccessUtc => $composableBuilder(
    column: $table.lastPullSuccessUtc,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get serverTimeAnchorUtc => $composableBuilder(
    column: $table.serverTimeAnchorUtc,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get monotonicAnchorMs => $composableBuilder(
    column: $table.monotonicAnchorMs,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SyncMetasTableAnnotationComposer
    extends Composer<_$JagaDatabase, $SyncMetasTable> {
  $$SyncMetasTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get accountId =>
      $composableBuilder(column: $table.accountId, builder: (column) => column);

  GeneratedColumn<String> get communityId => $composableBuilder(
    column: $table.communityId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get mode =>
      $composableBuilder(column: $table.mode, builder: (column) => column);

  GeneratedColumn<int> get scopeEpoch => $composableBuilder(
    column: $table.scopeEpoch,
    builder: (column) => column,
  );

  GeneratedColumn<String> get cursor =>
      $composableBuilder(column: $table.cursor, builder: (column) => column);

  GeneratedColumn<DateTime> get lastPushSuccessUtc => $composableBuilder(
    column: $table.lastPushSuccessUtc,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get lastPullSuccessUtc => $composableBuilder(
    column: $table.lastPullSuccessUtc,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get serverTimeAnchorUtc => $composableBuilder(
    column: $table.serverTimeAnchorUtc,
    builder: (column) => column,
  );

  GeneratedColumn<int> get monotonicAnchorMs => $composableBuilder(
    column: $table.monotonicAnchorMs,
    builder: (column) => column,
  );
}

class $$SyncMetasTableTableManager
    extends
        RootTableManager<
          _$JagaDatabase,
          $SyncMetasTable,
          SyncMeta,
          $$SyncMetasTableFilterComposer,
          $$SyncMetasTableOrderingComposer,
          $$SyncMetasTableAnnotationComposer,
          $$SyncMetasTableCreateCompanionBuilder,
          $$SyncMetasTableUpdateCompanionBuilder,
          (SyncMeta, BaseReferences<_$JagaDatabase, $SyncMetasTable, SyncMeta>),
          SyncMeta,
          PrefetchHooks Function()
        > {
  $$SyncMetasTableTableManager(_$JagaDatabase db, $SyncMetasTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SyncMetasTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SyncMetasTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SyncMetasTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> accountId = const Value.absent(),
                Value<String> communityId = const Value.absent(),
                Value<String> mode = const Value.absent(),
                Value<int> scopeEpoch = const Value.absent(),
                Value<String?> cursor = const Value.absent(),
                Value<DateTime?> lastPushSuccessUtc = const Value.absent(),
                Value<DateTime?> lastPullSuccessUtc = const Value.absent(),
                Value<DateTime?> serverTimeAnchorUtc = const Value.absent(),
                Value<int?> monotonicAnchorMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SyncMetasCompanion(
                accountId: accountId,
                communityId: communityId,
                mode: mode,
                scopeEpoch: scopeEpoch,
                cursor: cursor,
                lastPushSuccessUtc: lastPushSuccessUtc,
                lastPullSuccessUtc: lastPullSuccessUtc,
                serverTimeAnchorUtc: serverTimeAnchorUtc,
                monotonicAnchorMs: monotonicAnchorMs,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String accountId,
                required String communityId,
                Value<String> mode = const Value.absent(),
                Value<int> scopeEpoch = const Value.absent(),
                Value<String?> cursor = const Value.absent(),
                Value<DateTime?> lastPushSuccessUtc = const Value.absent(),
                Value<DateTime?> lastPullSuccessUtc = const Value.absent(),
                Value<DateTime?> serverTimeAnchorUtc = const Value.absent(),
                Value<int?> monotonicAnchorMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SyncMetasCompanion.insert(
                accountId: accountId,
                communityId: communityId,
                mode: mode,
                scopeEpoch: scopeEpoch,
                cursor: cursor,
                lastPushSuccessUtc: lastPushSuccessUtc,
                lastPullSuccessUtc: lastPullSuccessUtc,
                serverTimeAnchorUtc: serverTimeAnchorUtc,
                monotonicAnchorMs: monotonicAnchorMs,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SyncMetasTable, SyncMeta>(table),
                  BaseReferences<_$JagaDatabase, $SyncMetasTable, SyncMeta>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SyncMetasTableProcessedTableManager =
    ProcessedTableManager<
      _$JagaDatabase,
      $SyncMetasTable,
      SyncMeta,
      $$SyncMetasTableFilterComposer,
      $$SyncMetasTableOrderingComposer,
      $$SyncMetasTableAnnotationComposer,
      $$SyncMetasTableCreateCompanionBuilder,
      $$SyncMetasTableUpdateCompanionBuilder,
      (SyncMeta, BaseReferences<_$JagaDatabase, $SyncMetasTable, SyncMeta>),
      SyncMeta,
      PrefetchHooks Function()
    >;
typedef $$ScopedSyncSnapshotsTableCreateCompanionBuilder =
    ScopedSyncSnapshotsCompanion Function({
      required String accountId,
      required String communityId,
      required String mode,
      required String dataMode,
      required int scopeEpoch,
      required int epoch,
      required int lastSequence,
      required String cursor,
      required Uint8List encryptedProjections,
      Value<int> rowid,
    });
typedef $$ScopedSyncSnapshotsTableUpdateCompanionBuilder =
    ScopedSyncSnapshotsCompanion Function({
      Value<String> accountId,
      Value<String> communityId,
      Value<String> mode,
      Value<String> dataMode,
      Value<int> scopeEpoch,
      Value<int> epoch,
      Value<int> lastSequence,
      Value<String> cursor,
      Value<Uint8List> encryptedProjections,
      Value<int> rowid,
    });

class $$ScopedSyncSnapshotsTableFilterComposer
    extends Composer<_$JagaDatabase, $ScopedSyncSnapshotsTable> {
  $$ScopedSyncSnapshotsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get communityId => $composableBuilder(
    column: $table.communityId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mode => $composableBuilder(
    column: $table.mode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get dataMode => $composableBuilder(
    column: $table.dataMode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get scopeEpoch => $composableBuilder(
    column: $table.scopeEpoch,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get epoch => $composableBuilder(
    column: $table.epoch,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lastSequence => $composableBuilder(
    column: $table.lastSequence,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get cursor => $composableBuilder(
    column: $table.cursor,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<Uint8List> get encryptedProjections => $composableBuilder(
    column: $table.encryptedProjections,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ScopedSyncSnapshotsTableOrderingComposer
    extends Composer<_$JagaDatabase, $ScopedSyncSnapshotsTable> {
  $$ScopedSyncSnapshotsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get communityId => $composableBuilder(
    column: $table.communityId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mode => $composableBuilder(
    column: $table.mode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get dataMode => $composableBuilder(
    column: $table.dataMode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get scopeEpoch => $composableBuilder(
    column: $table.scopeEpoch,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get epoch => $composableBuilder(
    column: $table.epoch,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lastSequence => $composableBuilder(
    column: $table.lastSequence,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get cursor => $composableBuilder(
    column: $table.cursor,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<Uint8List> get encryptedProjections => $composableBuilder(
    column: $table.encryptedProjections,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ScopedSyncSnapshotsTableAnnotationComposer
    extends Composer<_$JagaDatabase, $ScopedSyncSnapshotsTable> {
  $$ScopedSyncSnapshotsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get accountId =>
      $composableBuilder(column: $table.accountId, builder: (column) => column);

  GeneratedColumn<String> get communityId => $composableBuilder(
    column: $table.communityId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get mode =>
      $composableBuilder(column: $table.mode, builder: (column) => column);

  GeneratedColumn<String> get dataMode =>
      $composableBuilder(column: $table.dataMode, builder: (column) => column);

  GeneratedColumn<int> get scopeEpoch => $composableBuilder(
    column: $table.scopeEpoch,
    builder: (column) => column,
  );

  GeneratedColumn<int> get epoch =>
      $composableBuilder(column: $table.epoch, builder: (column) => column);

  GeneratedColumn<int> get lastSequence => $composableBuilder(
    column: $table.lastSequence,
    builder: (column) => column,
  );

  GeneratedColumn<String> get cursor =>
      $composableBuilder(column: $table.cursor, builder: (column) => column);

  GeneratedColumn<Uint8List> get encryptedProjections => $composableBuilder(
    column: $table.encryptedProjections,
    builder: (column) => column,
  );
}

class $$ScopedSyncSnapshotsTableTableManager
    extends
        RootTableManager<
          _$JagaDatabase,
          $ScopedSyncSnapshotsTable,
          ScopedSyncSnapshot,
          $$ScopedSyncSnapshotsTableFilterComposer,
          $$ScopedSyncSnapshotsTableOrderingComposer,
          $$ScopedSyncSnapshotsTableAnnotationComposer,
          $$ScopedSyncSnapshotsTableCreateCompanionBuilder,
          $$ScopedSyncSnapshotsTableUpdateCompanionBuilder,
          (
            ScopedSyncSnapshot,
            BaseReferences<
              _$JagaDatabase,
              $ScopedSyncSnapshotsTable,
              ScopedSyncSnapshot
            >,
          ),
          ScopedSyncSnapshot,
          PrefetchHooks Function()
        > {
  $$ScopedSyncSnapshotsTableTableManager(
    _$JagaDatabase db,
    $ScopedSyncSnapshotsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ScopedSyncSnapshotsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ScopedSyncSnapshotsTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$ScopedSyncSnapshotsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> accountId = const Value.absent(),
                Value<String> communityId = const Value.absent(),
                Value<String> mode = const Value.absent(),
                Value<String> dataMode = const Value.absent(),
                Value<int> scopeEpoch = const Value.absent(),
                Value<int> epoch = const Value.absent(),
                Value<int> lastSequence = const Value.absent(),
                Value<String> cursor = const Value.absent(),
                Value<Uint8List> encryptedProjections = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ScopedSyncSnapshotsCompanion(
                accountId: accountId,
                communityId: communityId,
                mode: mode,
                dataMode: dataMode,
                scopeEpoch: scopeEpoch,
                epoch: epoch,
                lastSequence: lastSequence,
                cursor: cursor,
                encryptedProjections: encryptedProjections,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String accountId,
                required String communityId,
                required String mode,
                required String dataMode,
                required int scopeEpoch,
                required int epoch,
                required int lastSequence,
                required String cursor,
                required Uint8List encryptedProjections,
                Value<int> rowid = const Value.absent(),
              }) => ScopedSyncSnapshotsCompanion.insert(
                accountId: accountId,
                communityId: communityId,
                mode: mode,
                dataMode: dataMode,
                scopeEpoch: scopeEpoch,
                epoch: epoch,
                lastSequence: lastSequence,
                cursor: cursor,
                encryptedProjections: encryptedProjections,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ScopedSyncSnapshotsTable, ScopedSyncSnapshot>(
                    table,
                  ),
                  BaseReferences<
                    _$JagaDatabase,
                    $ScopedSyncSnapshotsTable,
                    ScopedSyncSnapshot
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ScopedSyncSnapshotsTableProcessedTableManager =
    ProcessedTableManager<
      _$JagaDatabase,
      $ScopedSyncSnapshotsTable,
      ScopedSyncSnapshot,
      $$ScopedSyncSnapshotsTableFilterComposer,
      $$ScopedSyncSnapshotsTableOrderingComposer,
      $$ScopedSyncSnapshotsTableAnnotationComposer,
      $$ScopedSyncSnapshotsTableCreateCompanionBuilder,
      $$ScopedSyncSnapshotsTableUpdateCompanionBuilder,
      (
        ScopedSyncSnapshot,
        BaseReferences<
          _$JagaDatabase,
          $ScopedSyncSnapshotsTable,
          ScopedSyncSnapshot
        >,
      ),
      ScopedSyncSnapshot,
      PrefetchHooks Function()
    >;
typedef $$InboxItemsTableCreateCompanionBuilder =
    InboxItemsCompanion Function({
      required String itemId,
      required String accountId,
      Value<String> mode,
      required String kind,
      required String title,
      required String body,
      required DateTime createdAtUtc,
      Value<DateTime?> readAtUtc,
      Value<int> rowid,
    });
typedef $$InboxItemsTableUpdateCompanionBuilder =
    InboxItemsCompanion Function({
      Value<String> itemId,
      Value<String> accountId,
      Value<String> mode,
      Value<String> kind,
      Value<String> title,
      Value<String> body,
      Value<DateTime> createdAtUtc,
      Value<DateTime?> readAtUtc,
      Value<int> rowid,
    });

class $$InboxItemsTableFilterComposer
    extends Composer<_$JagaDatabase, $InboxItemsTable> {
  $$InboxItemsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get itemId => $composableBuilder(
    column: $table.itemId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mode => $composableBuilder(
    column: $table.mode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAtUtc => $composableBuilder(
    column: $table.createdAtUtc,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get readAtUtc => $composableBuilder(
    column: $table.readAtUtc,
    builder: (column) => ColumnFilters(column),
  );
}

class $$InboxItemsTableOrderingComposer
    extends Composer<_$JagaDatabase, $InboxItemsTable> {
  $$InboxItemsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get itemId => $composableBuilder(
    column: $table.itemId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mode => $composableBuilder(
    column: $table.mode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAtUtc => $composableBuilder(
    column: $table.createdAtUtc,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get readAtUtc => $composableBuilder(
    column: $table.readAtUtc,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$InboxItemsTableAnnotationComposer
    extends Composer<_$JagaDatabase, $InboxItemsTable> {
  $$InboxItemsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get itemId =>
      $composableBuilder(column: $table.itemId, builder: (column) => column);

  GeneratedColumn<String> get accountId =>
      $composableBuilder(column: $table.accountId, builder: (column) => column);

  GeneratedColumn<String> get mode =>
      $composableBuilder(column: $table.mode, builder: (column) => column);

  GeneratedColumn<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get body =>
      $composableBuilder(column: $table.body, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAtUtc => $composableBuilder(
    column: $table.createdAtUtc,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get readAtUtc =>
      $composableBuilder(column: $table.readAtUtc, builder: (column) => column);
}

class $$InboxItemsTableTableManager
    extends
        RootTableManager<
          _$JagaDatabase,
          $InboxItemsTable,
          InboxItem,
          $$InboxItemsTableFilterComposer,
          $$InboxItemsTableOrderingComposer,
          $$InboxItemsTableAnnotationComposer,
          $$InboxItemsTableCreateCompanionBuilder,
          $$InboxItemsTableUpdateCompanionBuilder,
          (
            InboxItem,
            BaseReferences<_$JagaDatabase, $InboxItemsTable, InboxItem>,
          ),
          InboxItem,
          PrefetchHooks Function()
        > {
  $$InboxItemsTableTableManager(_$JagaDatabase db, $InboxItemsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$InboxItemsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$InboxItemsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$InboxItemsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> itemId = const Value.absent(),
                Value<String> accountId = const Value.absent(),
                Value<String> mode = const Value.absent(),
                Value<String> kind = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String> body = const Value.absent(),
                Value<DateTime> createdAtUtc = const Value.absent(),
                Value<DateTime?> readAtUtc = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => InboxItemsCompanion(
                itemId: itemId,
                accountId: accountId,
                mode: mode,
                kind: kind,
                title: title,
                body: body,
                createdAtUtc: createdAtUtc,
                readAtUtc: readAtUtc,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String itemId,
                required String accountId,
                Value<String> mode = const Value.absent(),
                required String kind,
                required String title,
                required String body,
                required DateTime createdAtUtc,
                Value<DateTime?> readAtUtc = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => InboxItemsCompanion.insert(
                itemId: itemId,
                accountId: accountId,
                mode: mode,
                kind: kind,
                title: title,
                body: body,
                createdAtUtc: createdAtUtc,
                readAtUtc: readAtUtc,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$InboxItemsTable, InboxItem>(table),
                  BaseReferences<_$JagaDatabase, $InboxItemsTable, InboxItem>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$InboxItemsTableProcessedTableManager =
    ProcessedTableManager<
      _$JagaDatabase,
      $InboxItemsTable,
      InboxItem,
      $$InboxItemsTableFilterComposer,
      $$InboxItemsTableOrderingComposer,
      $$InboxItemsTableAnnotationComposer,
      $$InboxItemsTableCreateCompanionBuilder,
      $$InboxItemsTableUpdateCompanionBuilder,
      (InboxItem, BaseReferences<_$JagaDatabase, $InboxItemsTable, InboxItem>),
      InboxItem,
      PrefetchHooks Function()
    >;
typedef $$PublicRoadGraphsTableCreateCompanionBuilder =
    PublicRoadGraphsCompanion Function({
      required String communityId,
      required String mode,
      required String dataMode,
      required int graphVersion,
      required int routingRevision,
      required String sourceLabel,
      required DateTime asOfUtc,
      required String payloadJson,
      required DateTime cachedAtUtc,
      Value<int> rowid,
    });
typedef $$PublicRoadGraphsTableUpdateCompanionBuilder =
    PublicRoadGraphsCompanion Function({
      Value<String> communityId,
      Value<String> mode,
      Value<String> dataMode,
      Value<int> graphVersion,
      Value<int> routingRevision,
      Value<String> sourceLabel,
      Value<DateTime> asOfUtc,
      Value<String> payloadJson,
      Value<DateTime> cachedAtUtc,
      Value<int> rowid,
    });

class $$PublicRoadGraphsTableFilterComposer
    extends Composer<_$JagaDatabase, $PublicRoadGraphsTable> {
  $$PublicRoadGraphsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get communityId => $composableBuilder(
    column: $table.communityId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mode => $composableBuilder(
    column: $table.mode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get dataMode => $composableBuilder(
    column: $table.dataMode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get graphVersion => $composableBuilder(
    column: $table.graphVersion,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get routingRevision => $composableBuilder(
    column: $table.routingRevision,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sourceLabel => $composableBuilder(
    column: $table.sourceLabel,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get asOfUtc => $composableBuilder(
    column: $table.asOfUtc,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get cachedAtUtc => $composableBuilder(
    column: $table.cachedAtUtc,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PublicRoadGraphsTableOrderingComposer
    extends Composer<_$JagaDatabase, $PublicRoadGraphsTable> {
  $$PublicRoadGraphsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get communityId => $composableBuilder(
    column: $table.communityId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mode => $composableBuilder(
    column: $table.mode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get dataMode => $composableBuilder(
    column: $table.dataMode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get graphVersion => $composableBuilder(
    column: $table.graphVersion,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get routingRevision => $composableBuilder(
    column: $table.routingRevision,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sourceLabel => $composableBuilder(
    column: $table.sourceLabel,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get asOfUtc => $composableBuilder(
    column: $table.asOfUtc,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get cachedAtUtc => $composableBuilder(
    column: $table.cachedAtUtc,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PublicRoadGraphsTableAnnotationComposer
    extends Composer<_$JagaDatabase, $PublicRoadGraphsTable> {
  $$PublicRoadGraphsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get communityId => $composableBuilder(
    column: $table.communityId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get mode =>
      $composableBuilder(column: $table.mode, builder: (column) => column);

  GeneratedColumn<String> get dataMode =>
      $composableBuilder(column: $table.dataMode, builder: (column) => column);

  GeneratedColumn<int> get graphVersion => $composableBuilder(
    column: $table.graphVersion,
    builder: (column) => column,
  );

  GeneratedColumn<int> get routingRevision => $composableBuilder(
    column: $table.routingRevision,
    builder: (column) => column,
  );

  GeneratedColumn<String> get sourceLabel => $composableBuilder(
    column: $table.sourceLabel,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get asOfUtc =>
      $composableBuilder(column: $table.asOfUtc, builder: (column) => column);

  GeneratedColumn<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get cachedAtUtc => $composableBuilder(
    column: $table.cachedAtUtc,
    builder: (column) => column,
  );
}

class $$PublicRoadGraphsTableTableManager
    extends
        RootTableManager<
          _$JagaDatabase,
          $PublicRoadGraphsTable,
          PublicRoadGraph,
          $$PublicRoadGraphsTableFilterComposer,
          $$PublicRoadGraphsTableOrderingComposer,
          $$PublicRoadGraphsTableAnnotationComposer,
          $$PublicRoadGraphsTableCreateCompanionBuilder,
          $$PublicRoadGraphsTableUpdateCompanionBuilder,
          (
            PublicRoadGraph,
            BaseReferences<
              _$JagaDatabase,
              $PublicRoadGraphsTable,
              PublicRoadGraph
            >,
          ),
          PublicRoadGraph,
          PrefetchHooks Function()
        > {
  $$PublicRoadGraphsTableTableManager(
    _$JagaDatabase db,
    $PublicRoadGraphsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PublicRoadGraphsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PublicRoadGraphsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PublicRoadGraphsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> communityId = const Value.absent(),
                Value<String> mode = const Value.absent(),
                Value<String> dataMode = const Value.absent(),
                Value<int> graphVersion = const Value.absent(),
                Value<int> routingRevision = const Value.absent(),
                Value<String> sourceLabel = const Value.absent(),
                Value<DateTime> asOfUtc = const Value.absent(),
                Value<String> payloadJson = const Value.absent(),
                Value<DateTime> cachedAtUtc = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PublicRoadGraphsCompanion(
                communityId: communityId,
                mode: mode,
                dataMode: dataMode,
                graphVersion: graphVersion,
                routingRevision: routingRevision,
                sourceLabel: sourceLabel,
                asOfUtc: asOfUtc,
                payloadJson: payloadJson,
                cachedAtUtc: cachedAtUtc,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String communityId,
                required String mode,
                required String dataMode,
                required int graphVersion,
                required int routingRevision,
                required String sourceLabel,
                required DateTime asOfUtc,
                required String payloadJson,
                required DateTime cachedAtUtc,
                Value<int> rowid = const Value.absent(),
              }) => PublicRoadGraphsCompanion.insert(
                communityId: communityId,
                mode: mode,
                dataMode: dataMode,
                graphVersion: graphVersion,
                routingRevision: routingRevision,
                sourceLabel: sourceLabel,
                asOfUtc: asOfUtc,
                payloadJson: payloadJson,
                cachedAtUtc: cachedAtUtc,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PublicRoadGraphsTable, PublicRoadGraph>(table),
                  BaseReferences<
                    _$JagaDatabase,
                    $PublicRoadGraphsTable,
                    PublicRoadGraph
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$PublicRoadGraphsTableProcessedTableManager =
    ProcessedTableManager<
      _$JagaDatabase,
      $PublicRoadGraphsTable,
      PublicRoadGraph,
      $$PublicRoadGraphsTableFilterComposer,
      $$PublicRoadGraphsTableOrderingComposer,
      $$PublicRoadGraphsTableAnnotationComposer,
      $$PublicRoadGraphsTableCreateCompanionBuilder,
      $$PublicRoadGraphsTableUpdateCompanionBuilder,
      (
        PublicRoadGraph,
        BaseReferences<_$JagaDatabase, $PublicRoadGraphsTable, PublicRoadGraph>,
      ),
      PublicRoadGraph,
      PrefetchHooks Function()
    >;
typedef $$RoadReportDraftsTableCreateCompanionBuilder =
    RoadReportDraftsCompanion Function({
      required String draftId,
      required String accountId,
      required String communityId,
      required String mode,
      required String dataMode,
      required String segmentId,
      required String segmentLabel,
      required String category,
      required String direction,
      required String profile,
      Value<String?> note,
      Value<String?> photoBase64,
      Value<int?> graphVersion,
      required DateTime observedAtUtc,
      required DateTime createdAtUtc,
      Value<String?> lastErrorCode,
      Value<int> rowid,
    });
typedef $$RoadReportDraftsTableUpdateCompanionBuilder =
    RoadReportDraftsCompanion Function({
      Value<String> draftId,
      Value<String> accountId,
      Value<String> communityId,
      Value<String> mode,
      Value<String> dataMode,
      Value<String> segmentId,
      Value<String> segmentLabel,
      Value<String> category,
      Value<String> direction,
      Value<String> profile,
      Value<String?> note,
      Value<String?> photoBase64,
      Value<int?> graphVersion,
      Value<DateTime> observedAtUtc,
      Value<DateTime> createdAtUtc,
      Value<String?> lastErrorCode,
      Value<int> rowid,
    });

class $$RoadReportDraftsTableFilterComposer
    extends Composer<_$JagaDatabase, $RoadReportDraftsTable> {
  $$RoadReportDraftsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get draftId => $composableBuilder(
    column: $table.draftId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get communityId => $composableBuilder(
    column: $table.communityId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mode => $composableBuilder(
    column: $table.mode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get dataMode => $composableBuilder(
    column: $table.dataMode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get segmentId => $composableBuilder(
    column: $table.segmentId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get segmentLabel => $composableBuilder(
    column: $table.segmentLabel,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get category => $composableBuilder(
    column: $table.category,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get direction => $composableBuilder(
    column: $table.direction,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get profile => $composableBuilder(
    column: $table.profile,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get note => $composableBuilder(
    column: $table.note,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get photoBase64 => $composableBuilder(
    column: $table.photoBase64,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get graphVersion => $composableBuilder(
    column: $table.graphVersion,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get observedAtUtc => $composableBuilder(
    column: $table.observedAtUtc,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAtUtc => $composableBuilder(
    column: $table.createdAtUtc,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get lastErrorCode => $composableBuilder(
    column: $table.lastErrorCode,
    builder: (column) => ColumnFilters(column),
  );
}

class $$RoadReportDraftsTableOrderingComposer
    extends Composer<_$JagaDatabase, $RoadReportDraftsTable> {
  $$RoadReportDraftsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get draftId => $composableBuilder(
    column: $table.draftId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get communityId => $composableBuilder(
    column: $table.communityId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mode => $composableBuilder(
    column: $table.mode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get dataMode => $composableBuilder(
    column: $table.dataMode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get segmentId => $composableBuilder(
    column: $table.segmentId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get segmentLabel => $composableBuilder(
    column: $table.segmentLabel,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get category => $composableBuilder(
    column: $table.category,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get direction => $composableBuilder(
    column: $table.direction,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get profile => $composableBuilder(
    column: $table.profile,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get note => $composableBuilder(
    column: $table.note,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get photoBase64 => $composableBuilder(
    column: $table.photoBase64,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get graphVersion => $composableBuilder(
    column: $table.graphVersion,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get observedAtUtc => $composableBuilder(
    column: $table.observedAtUtc,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAtUtc => $composableBuilder(
    column: $table.createdAtUtc,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get lastErrorCode => $composableBuilder(
    column: $table.lastErrorCode,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$RoadReportDraftsTableAnnotationComposer
    extends Composer<_$JagaDatabase, $RoadReportDraftsTable> {
  $$RoadReportDraftsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get draftId =>
      $composableBuilder(column: $table.draftId, builder: (column) => column);

  GeneratedColumn<String> get accountId =>
      $composableBuilder(column: $table.accountId, builder: (column) => column);

  GeneratedColumn<String> get communityId => $composableBuilder(
    column: $table.communityId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get mode =>
      $composableBuilder(column: $table.mode, builder: (column) => column);

  GeneratedColumn<String> get dataMode =>
      $composableBuilder(column: $table.dataMode, builder: (column) => column);

  GeneratedColumn<String> get segmentId =>
      $composableBuilder(column: $table.segmentId, builder: (column) => column);

  GeneratedColumn<String> get segmentLabel => $composableBuilder(
    column: $table.segmentLabel,
    builder: (column) => column,
  );

  GeneratedColumn<String> get category =>
      $composableBuilder(column: $table.category, builder: (column) => column);

  GeneratedColumn<String> get direction =>
      $composableBuilder(column: $table.direction, builder: (column) => column);

  GeneratedColumn<String> get profile =>
      $composableBuilder(column: $table.profile, builder: (column) => column);

  GeneratedColumn<String> get note =>
      $composableBuilder(column: $table.note, builder: (column) => column);

  GeneratedColumn<String> get photoBase64 => $composableBuilder(
    column: $table.photoBase64,
    builder: (column) => column,
  );

  GeneratedColumn<int> get graphVersion => $composableBuilder(
    column: $table.graphVersion,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get observedAtUtc => $composableBuilder(
    column: $table.observedAtUtc,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get createdAtUtc => $composableBuilder(
    column: $table.createdAtUtc,
    builder: (column) => column,
  );

  GeneratedColumn<String> get lastErrorCode => $composableBuilder(
    column: $table.lastErrorCode,
    builder: (column) => column,
  );
}

class $$RoadReportDraftsTableTableManager
    extends
        RootTableManager<
          _$JagaDatabase,
          $RoadReportDraftsTable,
          RoadReportDraft,
          $$RoadReportDraftsTableFilterComposer,
          $$RoadReportDraftsTableOrderingComposer,
          $$RoadReportDraftsTableAnnotationComposer,
          $$RoadReportDraftsTableCreateCompanionBuilder,
          $$RoadReportDraftsTableUpdateCompanionBuilder,
          (
            RoadReportDraft,
            BaseReferences<
              _$JagaDatabase,
              $RoadReportDraftsTable,
              RoadReportDraft
            >,
          ),
          RoadReportDraft,
          PrefetchHooks Function()
        > {
  $$RoadReportDraftsTableTableManager(
    _$JagaDatabase db,
    $RoadReportDraftsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$RoadReportDraftsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$RoadReportDraftsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$RoadReportDraftsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> draftId = const Value.absent(),
                Value<String> accountId = const Value.absent(),
                Value<String> communityId = const Value.absent(),
                Value<String> mode = const Value.absent(),
                Value<String> dataMode = const Value.absent(),
                Value<String> segmentId = const Value.absent(),
                Value<String> segmentLabel = const Value.absent(),
                Value<String> category = const Value.absent(),
                Value<String> direction = const Value.absent(),
                Value<String> profile = const Value.absent(),
                Value<String?> note = const Value.absent(),
                Value<String?> photoBase64 = const Value.absent(),
                Value<int?> graphVersion = const Value.absent(),
                Value<DateTime> observedAtUtc = const Value.absent(),
                Value<DateTime> createdAtUtc = const Value.absent(),
                Value<String?> lastErrorCode = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => RoadReportDraftsCompanion(
                draftId: draftId,
                accountId: accountId,
                communityId: communityId,
                mode: mode,
                dataMode: dataMode,
                segmentId: segmentId,
                segmentLabel: segmentLabel,
                category: category,
                direction: direction,
                profile: profile,
                note: note,
                photoBase64: photoBase64,
                graphVersion: graphVersion,
                observedAtUtc: observedAtUtc,
                createdAtUtc: createdAtUtc,
                lastErrorCode: lastErrorCode,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String draftId,
                required String accountId,
                required String communityId,
                required String mode,
                required String dataMode,
                required String segmentId,
                required String segmentLabel,
                required String category,
                required String direction,
                required String profile,
                Value<String?> note = const Value.absent(),
                Value<String?> photoBase64 = const Value.absent(),
                Value<int?> graphVersion = const Value.absent(),
                required DateTime observedAtUtc,
                required DateTime createdAtUtc,
                Value<String?> lastErrorCode = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => RoadReportDraftsCompanion.insert(
                draftId: draftId,
                accountId: accountId,
                communityId: communityId,
                mode: mode,
                dataMode: dataMode,
                segmentId: segmentId,
                segmentLabel: segmentLabel,
                category: category,
                direction: direction,
                profile: profile,
                note: note,
                photoBase64: photoBase64,
                graphVersion: graphVersion,
                observedAtUtc: observedAtUtc,
                createdAtUtc: createdAtUtc,
                lastErrorCode: lastErrorCode,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$RoadReportDraftsTable, RoadReportDraft>(table),
                  BaseReferences<
                    _$JagaDatabase,
                    $RoadReportDraftsTable,
                    RoadReportDraft
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$RoadReportDraftsTableProcessedTableManager =
    ProcessedTableManager<
      _$JagaDatabase,
      $RoadReportDraftsTable,
      RoadReportDraft,
      $$RoadReportDraftsTableFilterComposer,
      $$RoadReportDraftsTableOrderingComposer,
      $$RoadReportDraftsTableAnnotationComposer,
      $$RoadReportDraftsTableCreateCompanionBuilder,
      $$RoadReportDraftsTableUpdateCompanionBuilder,
      (
        RoadReportDraft,
        BaseReferences<_$JagaDatabase, $RoadReportDraftsTable, RoadReportDraft>,
      ),
      RoadReportDraft,
      PrefetchHooks Function()
    >;

class $JagaDatabaseManager {
  final _$JagaDatabase _db;
  $JagaDatabaseManager(this._db);
  $$PublicVolcanoesTableTableManager get publicVolcanoes =>
      $$PublicVolcanoesTableTableManager(_db, _db.publicVolcanoes);
  $$PublicReportsTableTableManager get publicReports =>
      $$PublicReportsTableTableManager(_db, _db.publicReports);
  $$PublicGuidesTableTableManager get publicGuides =>
      $$PublicGuidesTableTableManager(_db, _db.publicGuides);
  $$PublicSitesTableTableManager get publicSites =>
      $$PublicSitesTableTableManager(_db, _db.publicSites);
  $$SessionMetasTableTableManager get sessionMetas =>
      $$SessionMetasTableTableManager(_db, _db.sessionMetas);
  $$ScopedCyclesTableTableManager get scopedCycles =>
      $$ScopedCyclesTableTableManager(_db, _db.scopedCycles);
  $$ScopedOperationsTableTableManager get scopedOperations =>
      $$ScopedOperationsTableTableManager(_db, _db.scopedOperations);
  $$ScopedHouseholdsTableTableManager get scopedHouseholds =>
      $$ScopedHouseholdsTableTableManager(_db, _db.scopedHouseholds);
  $$ScopedResidentsTableTableManager get scopedResidents =>
      $$ScopedResidentsTableTableManager(_db, _db.scopedResidents);
  $$ScopedTasksTableTableManager get scopedTasks =>
      $$ScopedTasksTableTableManager(_db, _db.scopedTasks);
  $$ScopedHelpRequestsTableTableManager get scopedHelpRequests =>
      $$ScopedHelpRequestsTableTableManager(_db, _db.scopedHelpRequests);
  $$OutboxEventsTableTableManager get outboxEvents =>
      $$OutboxEventsTableTableManager(_db, _db.outboxEvents);
  $$EventReceiptsTableTableManager get eventReceipts =>
      $$EventReceiptsTableTableManager(_db, _db.eventReceipts);
  $$LocalOverlaysTableTableManager get localOverlays =>
      $$LocalOverlaysTableTableManager(_db, _db.localOverlays);
  $$TrustRostersTableTableManager get trustRosters =>
      $$TrustRostersTableTableManager(_db, _db.trustRosters);
  $$SyncMetasTableTableManager get syncMetas =>
      $$SyncMetasTableTableManager(_db, _db.syncMetas);
  $$ScopedSyncSnapshotsTableTableManager get scopedSyncSnapshots =>
      $$ScopedSyncSnapshotsTableTableManager(_db, _db.scopedSyncSnapshots);
  $$InboxItemsTableTableManager get inboxItems =>
      $$InboxItemsTableTableManager(_db, _db.inboxItems);
  $$PublicRoadGraphsTableTableManager get publicRoadGraphs =>
      $$PublicRoadGraphsTableTableManager(_db, _db.publicRoadGraphs);
  $$RoadReportDraftsTableTableManager get roadReportDrafts =>
      $$RoadReportDraftsTableTableManager(_db, _db.roadReportDrafts);
}
