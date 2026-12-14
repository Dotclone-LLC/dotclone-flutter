import 'package:dotclone/dotclone.dart';
import 'package:flutter/material.dart';

// Replace these with your own (Dotclone > API Keys, and your agent's page).
const publicKey = 'pk_live_your_public_key';
const agentId = 'your_agent_id';

void main() => runApp(const MaterialApp(home: ShopPage()));

class ShopPage extends StatelessWidget {
  const ShopPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('My shop')),
      body: const Center(child: Text('Tap the button to chat with us.')),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Chat with us',
        onPressed: () => showDotcloneChat(
          context,
          publicKey: publicKey,
          agentId: agentId,
          title: 'Chat with us',
          customer: const ChatCustomer(name: 'Ann'), // optional
        ),
        child: const Icon(Icons.chat),
      ),
    );
  }
}
