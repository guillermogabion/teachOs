import 'package:flutter/material.dart';
import '../features/dashboard/dashboard_screen.dart';
import '../features/class_management/class_management_screen.dart';

// ─── Global Navigation Shell ─────────────────────────────────────────────────
class MainLayout extends StatefulWidget {
  const MainLayout({super.key});

  @override
  State<MainLayout> createState() => _MainLayoutState();
}

class _MainLayoutState extends State<MainLayout> {
  int _currentIndex = 0;

  final List<Widget> _screens = [
    const DashboardScreen(),
    const ClassManagementScreen(),
    const Scaffold(body: Center(child: Text('Assessment Screen'))),
    const Scaffold(body: Center(child: Text('AI Screen'))),
  ];

  void _onItemTapped(int index) {
    setState(() {
      _currentIndex = index;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(index: _currentIndex, children: _screens),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.04),
              blurRadius: 20,
              offset: const Offset(0, -5),
            ),
          ],
        ),
        child: SafeArea(
          child: Theme(
            // Overrides default splash and highlight colors for a cleaner look
            data: Theme.of(context).copyWith(
              splashColor: Colors.transparent,
              highlightColor: Colors.transparent,
            ),
            child: BottomNavigationBar(
              type: BottomNavigationBarType.fixed,
              currentIndex: _currentIndex,
              onTap: _onItemTapped,
              elevation: 0,
              backgroundColor: Colors.white,
              selectedItemColor: const Color(0xFF2563EB),
              unselectedItemColor: const Color(0xFF7A8294),
              selectedIconTheme: const IconThemeData(size: 26),
              unselectedIconTheme: const IconThemeData(size: 24),
              selectedLabelStyle: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 12,
                height: 1.5,
              ),
              unselectedLabelStyle: const TextStyle(
                fontWeight: FontWeight.w500,
                fontSize: 12,
                height: 1.5,
              ),
              items: const [
                BottomNavigationBarItem(
                  icon: Padding(
                    padding: EdgeInsets.only(bottom: 4.0),
                    child: Icon(Icons.home_filled),
                  ),
                  label: 'Home',
                ),
                BottomNavigationBarItem(
                  icon: Padding(
                    padding: EdgeInsets.only(bottom: 4.0),
                    child: Icon(Icons.connected_tv),
                  ),
                  label: 'Classroom',
                ),
                // BottomNavigationBarItem(
                //   icon: Padding(
                //     padding: EdgeInsets.only(bottom: 4.0),
                //     child: Icon(Icons.assessment_outlined),
                //   ),
                //   label: 'Assessment',
                // ),
                // BottomNavigationBarItem(
                //   icon: Padding(
                //     padding: EdgeInsets.only(bottom: 4.0),
                //     child: Icon(Icons.generating_tokens_outlined),
                //   ),
                //   label: 'AI',
                // ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
