import 'package:flutter/material.dart';

import '../widgets/auth_layout.dart';

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: authBackground,
    body: SafeArea(
      minimum: const EdgeInsets.only(top: 60, bottom: 20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // The 140px artwork includes about 17px of transparent left margin.
                Padding(
                  padding: const EdgeInsets.only(left: 24 - 17),
                  child: ClipRect(
                    child: Align(
                      alignment: const Alignment(-1, -0.44),
                      heightFactor: 97 / 140,
                      child: Image.asset(
                        'assets/images/sanaa_logo.png',
                        width: 140,
                        height: 140,
                        semanticLabel: 'SANAA',
                      ),
                    ),
                  ),
                ),
                AspectRatio(
                  aspectRatio: 393 / 445,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.asset(
                        'assets/images/living_room.png',
                        fit: BoxFit.cover,
                        excludeFromSemantics: true,
                      ),
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0x00f6f5f0), authBackground],
                            stops: [0.77, 1],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 17, 24, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Таны гэр\nТаны санаа',
                        style: TextStyle(
                          fontSize: 32,
                          height: 38 / 32,
                          fontWeight: FontWeight.bold,
                          color: Color(0xff216545),
                        ),
                      ),
                      const SizedBox(height: 32),
                      AuthButton(
                        welcome: true,
                        label: 'Эхлэх',
                        onPressed: () =>
                            Navigator.pushNamed(context, '/register'),
                      ),
                      Center(
                        child: TextButton(
                          onPressed: () =>
                              Navigator.pushNamed(context, '/login'),
                          child: const Wrap(
                            spacing: 8,
                            children: [
                              Text(
                                'Бүртгэлтэй юу?',
                                style: TextStyle(
                                  fontSize: 14,
                                  color: Color(0xff69736f),
                                  fontWeight: FontWeight.normal,
                                ),
                              ),
                              Text(
                                'Нэвтрэх',
                                style: TextStyle(
                                  fontSize: 14,
                                  color: authGreen,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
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
