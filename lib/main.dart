import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  runApp(MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Auth Demo',
      theme: ThemeData(
        primarySwatch: Colors.teal,
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            padding: EdgeInsets.symmetric(vertical: 14, horizontal: 20),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            textStyle: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
        ),
      ),
      home: SignInTestPage(),
    );
  }
}

class SignInTestPage extends StatefulWidget {
  const SignInTestPage({super.key});

  @override
  _SignInTestPageState createState() => _SignInTestPageState();
}

class _SignInTestPageState extends State<SignInTestPage> {
  final FlutterSecureStorage secureStorage = FlutterSecureStorage();

  String _status = 'Not signed in';

  final _firebaseLoginEndpoint =
      'http://192.168.1.76:8000/firebase/firebase-login/';
  final _meEndpoint = 'http://192.168.1.76:8000/api/auth/me/';
  final _emailLoginEndpoint = 'http://192.168.1.76:8000/api/auth/login/';
  final _logoutEndpoint = 'http://192.168.1.76:8000/api/auth/logout/';

  String? _jwtToken;
  Map<String, dynamic>? _userData;

  final TextEditingController emailCtrl = TextEditingController();
  final TextEditingController passCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _tryAutoLogin();
  }

  Future<void> _tryAutoLogin() async {
    final savedToken = await secureStorage.read(key: "jwt");

    if (savedToken != null) {
      _jwtToken = savedToken;
      await _loadProfile();
    }
  }

  Future<void> _googleSignIn() async {
    setState(() => _status = 'Signing in with Google...');
    try {
      final googleUser = await GoogleSignIn().signIn();
      if (googleUser == null) {
        setState(() => _status = 'Google sign-in cancelled');
        return;
      }

      final googleAuth = await googleUser.authentication;

      final credential = GoogleAuthProvider.credential(
        accessToken: googleAuth.accessToken,
        idToken: googleAuth.idToken,
      );

      await FirebaseAuth.instance.signInWithCredential(credential);

      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        setState(() => _status = 'Firebase user null');
        return;
      }

      final idToken = await user.getIdToken(true);
      setState(() => _status = 'Sending token to Django...');

      final resp = await http.post(
        Uri.parse(_firebaseLoginEndpoint),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'idToken': idToken}),
      );

      if (resp.statusCode != 200) {
        setState(() => _status = 'Server error: ${resp.body}');
        return;
      }

      final data = jsonDecode(resp.body);
      _jwtToken = data["access"];

      await secureStorage.write(key: "jwt", value: _jwtToken);

      await _loadProfile();
    } catch (e) {
      setState(() => _status = "Google login error: $e");
    }
  }

  Future<void> _emailLogin() async {
    final email = emailCtrl.text.trim();
    final pass = passCtrl.text.trim();

    if (email.isEmpty || pass.isEmpty) {
      setState(() => _status = "Please enter both fields");
      return;
    }

    setState(() => _status = "Signing in...");

    try {
      final resp = await http.post(
        Uri.parse(_emailLoginEndpoint),
        headers: {"Content-Type": "application/json"},
        body: jsonEncode({"email": email, "password": pass}),
      );

      if (resp.statusCode != 200) {
        setState(() => _status = "Login error: ${resp.body}");
        return;
      }

      final data = jsonDecode(resp.body);
      _jwtToken = data["access"];

      await secureStorage.write(key: "jwt", value: _jwtToken);

      await _loadProfile();
    } catch (e) {
      setState(() => _status = "Email login error: $e");
    }
  }

  Future<void> _loadProfile() async {
    if (_jwtToken == null) return;

    setState(() => _status = "Loading profile...");

    final resp = await http.get(
      Uri.parse(_meEndpoint),
      headers: {"Authorization": "Bearer $_jwtToken"},
    );

    if (resp.statusCode == 200) {
      _userData = jsonDecode(resp.body);
      setState(() => _status = "Logged in");
    } else {
      setState(() => _status = "Profile error: ${resp.body}");
    }
  }

  Future<void> _signOut() async {
    if (_jwtToken != null) {
      try {
        final resp = await http.post(
          Uri.parse(_logoutEndpoint),
          headers: {"Authorization": "Bearer $_jwtToken"},
        );
        debugPrint("Logout response: ${resp.statusCode} -> ${resp.body}");
      } catch (e) {
        debugPrint("Logout error: $e");
      }
    }

    await FirebaseAuth.instance.signOut();
    await GoogleSignIn().signOut();

    _jwtToken = null;
    _userData = null;
    emailCtrl.clear();
    passCtrl.clear();

    await secureStorage.delete(key: "jwt");

    setState(() => _status = "Not signed in");
  }

  @override
  Widget build(BuildContext context) {
    final loggedIn = _jwtToken != null;

    return Scaffold(
      appBar: AppBar(title: Text("Auth Demo"), centerTitle: true),
      body: SingleChildScrollView(
        padding: EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Text(
              _status,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16),
            ),
            SizedBox(height: 25),

            if (!loggedIn) _buildLoginForms(),
            if (loggedIn) _buildUserInfo(),

            SizedBox(height: 20),

            if (loggedIn)
              ElevatedButton.icon(
                icon: Icon(Icons.logout),
                label: Text("Sign Out"),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.redAccent,
                ),
                onPressed: _signOut,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildLoginForms() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Text(
            "Login with Email",
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
        ),
        SizedBox(height: 12),
        TextField(
          controller: emailCtrl,
          decoration: InputDecoration(
            labelText: "Email",
            border: OutlineInputBorder(),
          ),
        ),
        SizedBox(height: 12),

        TextField(
          controller: passCtrl,
          obscureText: true,
          decoration: InputDecoration(
            labelText: "Password",
            border: OutlineInputBorder(),
          ),
        ),
        SizedBox(height: 12),

        ElevatedButton.icon(
          icon: Icon(Icons.key),
          label: Text("Login"),
          onPressed: _emailLogin,
        ),

        SizedBox(height: 35),

        Align(
          alignment: Alignment.centerLeft,
          child: Text(
            "Or sign in with Google",
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
        ),
        SizedBox(height: 10),

        ElevatedButton.icon(
          icon: Icon(Icons.login),
          label: Text("Login with Google"),
          onPressed: _googleSignIn,
        ),
      ],
    );
  }

  Widget _buildUserInfo() {
    if (_userData == null) return SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          "User Info",
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        SizedBox(height: 12),

        _infoField("ID", _userData!["id"].toString()),
        _infoField("Email", _userData!["email"]),
        _infoField("Phone", _userData!["phone_number"] ?? "—"),
        _infoField("Age", _userData!["age"]?.toString() ?? "—"),
        _infoField("First Name", _userData!["first_name"]),
        _infoField("Last Name", _userData!["last_name"]),
      ],
    );
  }

  Widget _infoField(String label, String value) {
    return Container(
      margin: EdgeInsets.only(bottom: 10),
      padding: EdgeInsets.all(14),
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.grey.shade100,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              color: Colors.grey.shade700,
              fontWeight: FontWeight.bold,
            ),
          ),
          SizedBox(height: 4),
          Text(value, style: TextStyle(fontSize: 16)),
        ],
      ),
    );
  }
}
