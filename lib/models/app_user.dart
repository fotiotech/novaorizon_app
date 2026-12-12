class AppUser {
  final String id;
  final String? name;
  final String email;
  final String role;
  final String? image;

  const AppUser({
    required this.id,
    required this.email,
    required this.role,
    this.name,
    this.image,
  });

  factory AppUser.fromJson(Map<String, dynamic> json) {
    return AppUser(
      id: (json["_id"] ?? json["id"] ?? "").toString(),
      email: (json["email"] ?? "").toString(),
      role: (json["role"] ?? "customer").toString(),
      name: json["name"]?.toString(),
      image: json["image"]?.toString(),
    );
  }

  String get displayName {
    final value = name?.trim();
    if (value != null && value.isNotEmpty) return value;
    return email;
  }
}
