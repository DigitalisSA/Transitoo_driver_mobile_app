// Vehicle data models: VehicleModel, VehiclePhoto, VehicleDocument.
// Mirrors the /api/vehicules/{id} response exactly.

class VehiclePhoto {
  final int id;
  final String url;        // full resolved URL
  final String? description;

  VehiclePhoto({required this.id, required this.url, this.description});

  factory VehiclePhoto.fromJson(Map<String, dynamic> json) {
    // The API returns photo_url (e.g. "/uploads/vehicules/xxx.jpg")
    final photoUrl = json['photo_url'] as String? ?? json['url'] as String? ?? '';
    return VehiclePhoto(
      id: json['id'] ?? 0,
      url: photoUrl,
      description: json['description'],
    );
  }
}

class VehicleDocument {
  final int id;
  final String title;
  final String type;
  final String? url;
  final String? status;

  VehicleDocument({
    required this.id,
    required this.title,
    required this.type,
    this.url,
    this.status,
  });

  factory VehicleDocument.fromJson(Map<String, dynamic> json) {
    return VehicleDocument(
      id: json['id'] ?? 0,
      title: json['title'] ?? json['nom'] ?? 'Document',
      type: json['type'] ?? 'Unknown',
      url: json['url'] ?? json['fichier_url'],
      status: json['status'],
    );
  }

  bool get hasUrl => url != null && url!.isNotEmpty;
}

class VehicleModel {
  final int id;
  final String? vin;
  final String? immatriculation;
  final String? niu;
  final String? marque;
  final String? modele;
  final String? generation;
  final String? description;
  final String? couleur;
  final String? carburant;
  final String? transmission;
  final int? annee;
  final String? capaciteCharge;
  final String? statut;
  final String? numeroChassis;
  final List<VehiclePhoto> photos;
  final List<VehicleDocument> documents;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  VehicleModel({
    required this.id,
    this.vin,
    this.immatriculation,
    this.niu,
    this.marque,
    this.modele,
    this.generation,
    this.description,
    this.couleur,
    this.carburant,
    this.transmission,
    this.annee,
    this.capaciteCharge,
    this.statut,
    this.numeroChassis,
    this.photos = const [],
    this.documents = const [],
    this.createdAt,
    this.updatedAt,
  });

  factory VehicleModel.fromJson(Map<String, dynamic> json) {
    final data = json['data'] ?? json;

    return VehicleModel(
      id: data['id'] ?? 0,
      vin: data['vin'],
      immatriculation: data['immatriculation'],
      niu: data['niu'],
      marque: data['marque'],
      modele: data['modele'],
      generation: data['generation'],
      description: data['description'],
      couleur: data['couleur'],
      carburant: data['carburant'],
      transmission: data['transmission'],
      annee: data['annee'],
      capaciteCharge: data['capacite_charge'],
      statut: data['statut'],
      numeroChassis: data['numero_chassis'],
      photos: (data['VehiculePhotos'] as List<dynamic>?)
              ?.map((e) => VehiclePhoto.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      documents: (data['VehiculeDocuments'] as List<dynamic>?)
              ?.map((e) => VehicleDocument.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      createdAt: data['created_at'] != null
          ? DateTime.tryParse(data['created_at'])
          : null,
      updatedAt: data['updated_at'] != null
          ? DateTime.tryParse(data['updated_at'])
          : null,
    );
  }

  bool get isActive => statut?.toUpperCase() == 'ACTIVE';

  String get displayName => '${marque ?? ''} ${modele ?? ''}'.trim();

  String get heroImageUrl => photos.isNotEmpty ? photos.first.url : '';
}