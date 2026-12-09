import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const String supabaseUrl = 'https://oghzokzfkgckbkggjijk.supabase.co';
const String supabasePublishableKey =
    'sb_publishable_QKsHmrSR1uh_Ofvop4YsaQ_42Dj-WQu';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(
    url: supabaseUrl,
    anonKey: supabasePublishableKey,
  );
  runApp(const KizilkayaAracApp());
}

final supabase = Supabase.instance.client;

class KizilkayaAracApp extends StatelessWidget {
  const KizilkayaAracApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Kızılkaya Belediyesi Araç Takip',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF14532D),
          primary: const Color(0xFF14532D),
          surface: const Color(0xFFF8FAF8),
        ),
        useMaterial3: true,
      ),
      home: const AuthGate(),
    );
  }
}

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AuthState>(
      stream: supabase.auth.onAuthStateChange,
      builder: (context, snapshot) {
        final session = supabase.auth.currentSession;
        if (session == null) {
          return const LoginScreen();
        }
        return const PersonnelHomeScreen();
      },
    );
  }
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool _loading = false;
  String? _error;

  Future<void> _signIn() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await supabase.auth.signInWithPassword(
        email: _emailCtrl.text.trim(),
        password: _passCtrl.text,
      );
    } catch (e) {
      setState(() => _error = 'Giriş yapılamadı. Bilgilerinizi kontrol edin.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF14532D),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Card(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircleAvatar(
                    radius: 30,
                    backgroundColor: Color(0xFF14532D),
                    child: Text(
                      'KB',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 20,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'KIZILKAYA BELEDİYESİ',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
                  ),
                  const Text(
                    'Personel Araç Takip Uygulaması',
                    style: TextStyle(color: Colors.black54, fontSize: 13),
                  ),
                  const SizedBox(height: 20),
                  TextField(
                    controller: _emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText: 'E-posta Adresi',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _passCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Şifre',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _error!,
                      style: const TextStyle(color: Colors.red, fontSize: 12),
                    ),
                  ],
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: FilledButton(
                      onPressed: _loading ? null : _signIn,
                      child: Text(
                        _loading ? 'Giriş Yapılıyor...' : 'Giriş Yap',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class PersonnelHomeScreen extends StatefulWidget {
  const PersonnelHomeScreen({super.key});

  @override
  State<PersonnelHomeScreen> createState() => _PersonnelHomeScreenState();
}

class _PersonnelHomeScreenState extends State<PersonnelHomeScreen> {
  Map<String, dynamic>? _profile;
  List> _vehicles = [];
  Map<String, dynamic>? _activeTrip;
  Timer? _gpsTimer;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _gpsTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() => _loading = true);
    final uid = supabase.auth.currentUser!.id;

    final profile = await supabase
        .from('profiles')
        .select()
        .eq('id', uid)
        .maybeSingle();
    final vehicles = await supabase
        .from('vehicles')
        .select()
        .eq('is_active', true)
        .or('assigned_user.eq.$uid,assigned_user.is.null')
        .order('plate');
    final activeTrip = await supabase
        .from('trips')
        .select()
        .eq('personnel_id', uid)
        .eq('status', 'active')
        .maybeSingle();

    if (!mounted) return;
    setState(() {
      _profile = profile;
      _vehicles = List>.from(vehicles);
      _activeTrip = activeTrip;
      _loading = false;
    });

    if (_activeTrip != null) {
      _startGpsTracking(_activeTrip!['vehicle_id'].toString());
    } else {
      _stopGpsTracking();
    }
  }

  Future<bool> _ensureLocationPermission() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Lütfen telefonunuzun GPS / Konum servisini açın.'),
          ),
        );
      }
      return false;
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    return permission == LocationPermission.always ||
        permission == LocationPermission.whileInUse;
  }

  Future<void> _startGpsTracking(String vehicleId) async {
    final ok = await _ensureLocationPermission();
    if (!ok) return;
    _gpsTimer?.cancel();

    Future<void> sendPoint() async {
      try {
        final pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
          ),
        );
        await supabase.from('vehicle_locations').insert({
          'vehicle_id': vehicleId,
          'user_id': supabase.auth.currentUser!.id,
          'latitude': pos.latitude,
          'longitude': pos.longitude,
          'speed': pos.speed,
        });
      } catch (_) {}
    }

    await sendPoint();
    _gpsTimer = Timer.periodic(const Duration(seconds: 20), (_) => sendPoint());
  }

  void _stopGpsTracking() {
    _gpsTimer?.cancel();
    _gpsTimer = null;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF14532D),
        foregroundColor: Colors.white,
        title: const Text('Kızılkaya Belediyesi'),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _loadData),
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () async {
              _stopGpsTracking();
              await supabase.auth.signOut();
            },
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _loadData,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Card(
                    child: ListTile(
                      leading: const Icon(
                        Icons.person,
                        color: Color(0xFF14532D),
                      ),
                      title: Text(
                        _profile?['full_name']?.toString() ??
                            'Belediye Personeli',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      subtitle: Text(
                        _profile?['department']?.toString() ??
                            'Görevli Personel',
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFECFDF5),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFA7F3D0)),
                    ),
                    child: const Row(
                      children: [
                        Icon(
                          Icons.privacy_tip_outlined,
                          color: Color(0xFF14532D),
                        ),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Gizlilik Bilgilendirmesi: GPS konum takibi yalnızca görevi başlattığınız anda başlar ve görevi bitirdiğiniz anda otomatik durdurulur.',
                            style: TextStyle(
                              fontSize: 12,
                              color: Color(0xFF065F46),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (_activeTrip != null) ...[
                    Card(
                      color: const Color(0xFFFEF3C7),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'AKTİF GÖREV DEVAM EDİYOR',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF92400E),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Başlangıç Km: ${_activeTrip!['start_km']} km',
                            ),
                            const Text(
                              'GPS Konum Takibi Aktif (Görev bitince otomatik kapanır)',
                              style: TextStyle(fontSize: 12),
                            ),
                            const SizedBox(height: 12),
                            SizedBox(
                              width: double.infinity,
                              height: 48,
                              child: FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFFB45309),
                                ),
                                icon: const Icon(Icons.stop_circle),
                                label: const Text(
                                  'Görevi Bitir (5 Fotoğraf + Son Km)',
                                ),
                                onPressed: () async {
                                  final done = await Navigator.