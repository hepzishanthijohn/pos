import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:awesome_snackbar_content/awesome_snackbar_content.dart';
import 'package:rcspos/components/snackbar_helper.dart';
import 'package:rcspos/screens/posconfigpage.dart';
import 'package:rcspos/utils/urls.dart';

class Login extends StatelessWidget {
  const Login({
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          image: DecorationImage(
            image: AssetImage('assets/loginbgimage.jpg'),
            fit: BoxFit.cover,
          ),
        ),
        child: Container(
          // Add gradient overlay for better text readability
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.black.withOpacity(0.3),
                Colors.black.withOpacity(0.6),
              ],
            ),
          ),
          child: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                return Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: constraints.maxHeight - 32,
                      ),
                      child: IntrinsicHeight(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: const [
                            Spacer(flex: 1),
                            _UnifiedContent(),
                            Spacer(flex: 1),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _UnifiedContent extends StatefulWidget {
  const _UnifiedContent();

  @override
  State<_UnifiedContent> createState() => __UnifiedContentState();
}

class __UnifiedContentState extends State<_UnifiedContent> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _rememberMe = true;
  bool _isPasswordVisible = false;
  bool _isVerifying = false;

  @override
  void initState() {
    super.initState();
    _loadLoginData();
  }

  Future<void> _loadLoginData() async {
    final box = await Hive.openBox("login");
    final credentials = box.get("credentials");
    if (credentials != null) {
      _emailController.text = credentials["email"];
      _passwordController.text = credentials["password"];
      _rememberMe = credentials["status"];
      setState(() {});
    }
  }

  void _handleLogin() async {
    final box = await Hive.openBox("login");

    setState(() => _isVerifying = true);

    const url = "${baseurl}web/session/authenticate/";
    final payload = {
      "params": {
        "db": DB,
        "login": _emailController.text.toLowerCase(),
        "password": _passwordController.text,
      }
    };

    try {
      final response = await http.post(
        Uri.parse(url),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(payload),
      ).timeout(const Duration(seconds: 60));

      if (response.statusCode == 200) {
        final data = json.decode(response.body);

        if (data.containsKey("result")) {
          final session = response.headers[HttpHeaders.setCookieHeader]
                  ?.split(';')
                  .first ??
              '';
          await box.put("session_id", session);
          await box.put("userinfo", data['result']);

          if (_rememberMe) {
            await box.put("credentials", {
              "email": _emailController.text,
              "password": _passwordController.text,
              "status": _rememberMe,
            });
          } else {
            await box.delete("credentials");
          }

          showCustomSnackBar(
            context: context,
            title: "Login Successful!",
            message: "Welcome",
            backgroundColor: Colors.green,
            icon: Icons.check_circle,
          );

          Navigator.pushReplacement(
            context,
            MaterialPageRoute(builder: (_) => const POSConfigPage()),
          );
        } else {
          showCustomSnackBar(
            context: context,
            title: "Login Failed",
            message: "Invalid credentials",
            backgroundColor: Colors.red,
            icon: Icons.error,
          );
        }
      } else {
        throw Exception("Server error");
      }
    } catch (e) {
      // 🔌 Check if credentials exist in Hive
      final saved = box.get("credentials");

      if (saved != null &&
          saved["email"] == _emailController.text &&
          saved["password"] == _passwordController.text) {
        // ✅ Allow offline login only if user has logged in before
        await box.put("userinfo", {
          "name": saved["email"],
          "offline": true,
        });

        showCustomSnackBar(
          context: context,
          title: "Offline Mode",
          message: "You're currently logged in as an offline user",
          backgroundColor: Colors.orange,
          icon: Icons.wifi_off,
        );

        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (context) => POSConfigPage()),
        );
      } else {
        // ❌ First-time login must fail if server not reachable
        showCustomSnackBar(
          context: context,
          title: "Login Failed",
          message: "Cannot login without server on first attempt",
          backgroundColor: Colors.red,
          icon: Icons.error_outline,
        );
      }
    } finally {
      setState(() => _isVerifying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: double.infinity,
        constraints: const BoxConstraints(maxWidth: 400),
        decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.15),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: Colors.white.withOpacity(0.3),
          width: 1,
        ),
      ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 40),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Logo Section
                Container(
                  padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(66),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.1),
                  blurRadius: 10,
                  offset: const Offset(0, 5),
                ),
              ],
            ), child: Image.asset(
                    'assets/rcslogo.png',
                    height: 120,
                    width: 120,
                  ),
                ),
                const SizedBox(height: 20),
                
                // Title Section
                Text(
                  "RCS POS",
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    color: const Color.fromARGB(255, 4, 240, 165),
                    fontWeight: FontWeight.bold,
                    fontSize: 27,
                    letterSpacing: 1.2,
                  ),
                ),
                // const SizedBox(height: 0),
                // Text(
                //   "Point of Sale System",
                //   textAlign: TextAlign.center,
                //   style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                //     color: const Color.fromARGB(255, 250, 249, 249),
                //     fontSize: 16,
                //     letterSpacing: 0.5,
                //   ),
                // ),
                // const SizedBox(height: 2),
                 Text(
                  'Sign in to your account',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                     color: const Color.fromARGB(255, 224, 238, 33),
                    fontSize: 16,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 5),
                
                // Username Field
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Username',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: const Color.fromARGB(255, 255, 255, 255),
                      ),
                    ),
                    const SizedBox(height: 4),
                    TextFormField(
                      controller: _emailController,
                      decoration: InputDecoration(
                        hintText: 'Enter your username',
                        prefixIcon: const Icon(
                          Icons.person_outline_rounded,
                          color: Color.fromARGB(255, 44, 145, 113),
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide(color: Colors.grey[300]!),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide(color: Colors.grey[300]!),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: const BorderSide(
                            color: Color.fromARGB(255, 44, 145, 113),
                            width: 2,
                          ),
                        ),
                        filled: true,
                        fillColor: Colors.grey[50],
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 13,
                        ),
                      ),
                    ),
                  ],
                ),
                
                const SizedBox(height: 14),
                
                // Password Field
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Password',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: const Color.fromARGB(255, 255, 255, 255),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: _passwordController,
                      obscureText: !_isPasswordVisible,
                      decoration: InputDecoration(
                        hintText: 'Enter your password',
                        prefixIcon: const Icon(
                          Icons.lock_outline_rounded,
                          color: Color.fromARGB(255, 44, 145, 113),
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide(color: Colors.grey[300]!),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide(color: Colors.grey[300]!),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: const BorderSide(
                            color: Color.fromARGB(255, 44, 145, 113),
                            width: 2,
                          ),
                        ),
                        filled: true,
                        fillColor: Colors.grey[50],
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 13,
                        ),
                        suffixIcon: IconButton(
                          icon: Icon(
                            _isPasswordVisible ? Icons.visibility_off_rounded : Icons.visibility_rounded,
                            color: Colors.grey[600],
                          ),
                          onPressed: () => setState(() => _isPasswordVisible = !_isPasswordVisible),
                        ),
                      ),
                      validator: (val) =>
                          val == null || val.isEmpty ? 'Please enter password' : null,
                    ),
                  ],
                ),
                
                const SizedBox(height: 6),
                
                // Remember Me
                Row(
                  children: [
                    SizedBox(
                      height: 24,
                      width: 24,
                      child: Checkbox(
                        value: _rememberMe,
                        onChanged: (val) => setState(() => _rememberMe = val ?? true),
                        activeColor: const Color.fromARGB(255, 44, 145, 113),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(4),
                        ),
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      "Remember me",
                      style: TextStyle(
                        color: const Color.fromARGB(255, 253, 253, 253),
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
                
                const SizedBox(height: 12),
                
                // Sign In Button
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      gradient: const LinearGradient(
                        colors: [
                          Color.fromARGB(255, 44, 145, 113),
                          Color.fromARGB(255, 49, 163, 127),
                        ],
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: const Color.fromARGB(255, 44, 145, 113).withOpacity(0.4),
                          blurRadius: 12,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: ElevatedButton(
                      onPressed: _isVerifying
                          ? null
                          : () {
                              if (_formKey.currentState?.validate() ?? false) {
                                setState(() => _isVerifying = true);
                                _handleLogin();
                              }
                            },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.transparent,
                        shadowColor: Colors.transparent,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      child: _isVerifying
                          ? const SizedBox(
                              height: 24,
                              width: 24,
                              child: CircularProgressIndicator(
                                color: Colors.white,
                                strokeWidth: 2.5,
                              ),
                            )
                          : const Text(
                              'Sign In',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                                fontSize: 17,
                                letterSpacing: 0.5,
                              ),
                            ),
                    ),
                  ),
                ),
                
                const SizedBox(height: 4),
                
                // Security Info
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    // Icon(
                    //   Icons.security_rounded,
                    //   size: 18,
                    //   color: Colors.grey[600],
                    // ),
                    // const SizedBox(width: 8),
                    // Text(
                    //   'Secure Login',
                    //   style: TextStyle(
                    //     color: Colors.grey[600],
                    //     fontSize: 14,
                    //     fontWeight: FontWeight.w500,
                    //   ),
                    // ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}