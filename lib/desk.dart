import 'package:flutter/widgets.dart';

/// What a computer's window has open: customers stand next to the list there,
/// where a phone puts a page of their own on top of it.
class Desk extends ChangeNotifier {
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
    super.dispose();
  }
}
