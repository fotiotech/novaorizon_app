import "package:material_ui/material_ui.dart";

import "../cart_scope.dart";
import "cart_screen.dart";
import "category_screen.dart";
import "home_screen.dart";
import "my_orders_screen.dart";
import "profile_screen.dart";
import "search_screen.dart";

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [
          HomeScreen(
            onOpenProfile: () => setState(() => _index = 3),
            onOpenSearch: _openSearch,
          ),
          const CategoryScreen(),
          const CartScreen(),
          const ProfileScreen(),
          MyOrdersScreen(onSignIn: () => setState(() => _index = 3)),
        ],
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      floatingActionButton: Transform.scale(
        scale: 1.05,
        child: FloatingActionButton(
          onPressed: () => setState(() => _index = 4),
          tooltip: "My order",
          shape: const CircleBorder(),
          backgroundColor: Theme.of(context).colorScheme.primary,
          foregroundColor: Theme.of(context).colorScheme.onPrimary,
          child: const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.receipt_long_rounded, size: 18),
              SizedBox(height: 1),
              Text(
                "My order",
                style: TextStyle(fontSize: 7.5, fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.08),
              blurRadius: 14,
              offset: const Offset(0, -3),
            ),
          ],
        ),
        child: BottomAppBar(
          height: 62,
          color: Theme.of(context).colorScheme.surface,
          elevation: 0,
          clipBehavior: Clip.antiAlias,
          padding: const EdgeInsets.symmetric(horizontal: 2),
          shape: const _RoundedCircularNotch(),
          notchMargin: 8,
          child: Row(
            children: [
              Expanded(
                child: _navItem(
                  0,
                  Icons.storefront_outlined,
                  Icons.storefront,
                  "Shop",
                ),
              ),
              Expanded(
                child: _navItem(
                  1,
                  Icons.grid_view_outlined,
                  Icons.grid_view_rounded,
                  "Categories",
                ),
              ),
              const SizedBox(width: 104),
              Expanded(
                child: _navItem(
                  2,
                  Icons.shopping_bag_outlined,
                  Icons.shopping_bag,
                  "Cart",
                  cart: true,
                ),
              ),
              Expanded(
                child: _navItem(
                  3,
                  Icons.person_outline,
                  Icons.person,
                  "Profile",
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openSearch() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => const SearchScreen(),
      ),
    );
  }

  Widget _navItem(
    int index,
    IconData icon,
    IconData selectedIcon,
    String label, {
    bool cart = false,
  }) {
    final selected = _index == index;
    final count = cart ? CartScope.of(context).count : 0;
    final color = selected
        ? Theme.of(context).colorScheme.primary
        : Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
      child: InkWell(
        onTap: () => setState(() => _index = index),
        borderRadius: BorderRadius.circular(14),
        child: SizedBox(
          height: 50,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                width: 40,
                height: 28,
                decoration: BoxDecoration(
                  color: selected
                      ? Theme.of(context).colorScheme.primaryContainer
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Badge(
                  isLabelVisible: count > 0,
                  label: Text("$count"),
                  child: Icon(
                    selected ? selectedIcon : icon,
                    color: color,
                    size: selected ? 21 : 19,
                  ),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: selected ? 10 : 9,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoundedCircularNotch extends NotchedShape {
  const _RoundedCircularNotch();

  @override
  Path getOuterPath(Rect host, Rect? guest) {
    const roundedHost = RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    );
    const circularNotch = CircularNotchedRectangle();
    return Path.combine(
      PathOperation.intersect,
      roundedHost.getOuterPath(host),
      circularNotch.getOuterPath(host, guest),
    );
  }
}
