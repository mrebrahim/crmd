import 'package:flutter/widgets.dart';

enum Spot { list, chat, status, next }

/// What a computer's window has open: customers stand next to the list there,
/// where a phone puts a page of their own on top of it.
class Desk extends ChangeNotifier {
  Desk({this.touring = false});

  /// Whether this is the guided tour, and not the user's own.
  final bool touring;

  String? get contact => _contact;
  String? _contact;

  /// Goes to the search box from anywhere.
  final search = FocusNode(debugLabel: 'search');

  /// What was typed to each customer and not sent, while another is open.
  final drafts = <String, String>{};

  bool _searchAsked = false;

  void open(String? contactId) {
    _contact = contactId;
    notifyListeners();
  }

  /// What the guided tour is talking about; whoever draws it stands out.
  final pointed = ValueNotifier<Spot?>(null);

  int? _place;

  /// Goes to another place of the side menu.
  void go(int place) {
    _place = place;
    notifyListeners();
  }

  int? takePlace() {
    final place = _place;
    _place = null;
    return place;
  }

  void find() {
    _searchAsked = true;
    notifyListeners();
  }

  bool takeSearch() {
    final asked = _searchAsked;
    _searchAsked = false;
    return asked;
  }

  @override
  void dispose() {
    search.dispose();
    pointed.dispose();
    super.dispose();
  }
}
