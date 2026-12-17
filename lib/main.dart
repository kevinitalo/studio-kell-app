import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'splash_screen.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'firebase_options.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

// Cor de fundo compartilhada pelas telas do aplicativo.
const Color fundo = Color(0xFFFAF5F1);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  runApp(const App());
}

// ---------- Modelos e dados ----------
class Service {
  final String name;
  final int minutes;
  final double price;
  final String category;
  final String? id;

  const Service(this.name, this.minutes, this.price, this.category,
      {this.id});

  factory Service.fromDocument(
      QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final dados = doc.data();
    return Service(
      dados['nome'] as String? ?? 'Serviço',
      (dados['minutos'] as num?)?.toInt() ?? 60,
      (dados['preco'] as num?)?.toDouble() ?? 0,
      dados['categoria'] as String? ?? 'Outros',
      id: doc.id,
    );
  }
}

String brl(double v) => 'R\$ ${v.toStringAsFixed(2).replaceAll('.', ',')}';
String two(int n) => n.toString().padLeft(2, '0');
String fmt(DateTime d) =>
    '${two(d.day)}/${two(d.month)}/${d.year} às ${two(d.hour)}:00';

String chaveData(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)}';
String chaveHorario(DateTime d) => '${chaveData(d)}_${two(d.hour)}';

String formatarTelefone(String telefone) {
  final numeros = telefone.replaceAll(RegExp(r'\D'), '');
  if (numeros.length == 11) {
    return '(${numeros.substring(0, 2)}) ${numeros.substring(2, 7)}-${numeros.substring(7)}';
  }
  if (numeros.length == 10) {
    return '(${numeros.substring(0, 2)}) ${numeros.substring(2, 6)}-${numeros.substring(6)}';
  }
  return telefone;
}

// ---------- App ----------
class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Studio Kell Napoleão',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
        colorSchemeSeed: const Color(0xFFB5527A), useMaterial3: true),
    home: const SplashScreen(proximaTela: AuthGate()),
  );
}

// ---------- Verificação da sessão do usuário ----------
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.userChanges(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            backgroundColor: Color(0xFFFAF5F1),
            body: Center(
              child: CircularProgressIndicator(
                color: Color(0xFF49000E),
              ),
            ),
          );
        }

        final usuario = snapshot.data;

        if (usuario != null) {
          return FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            future: FirebaseFirestore.instance
                .collection('administradores')
                .doc(usuario.uid)
                .get(),
            builder: (context, adminSnapshot) {
              if (adminSnapshot.connectionState == ConnectionState.waiting) {
                return const Scaffold(
                  backgroundColor: Color(0xFFFAF5F1),
                  body: Center(
                    child: CircularProgressIndicator(color: Color(0xFF49000E)),
                  ),
                );
              }

              final dados = adminSnapshot.data?.data();
              final ehAdmin = dados != null && dados['ativo'] == true;
              if (ehAdmin) {
                return const AdminHomePage();
              }
              if (!usuario.emailVerified) {
                return VerificationEmailPage(email: usuario.email ?? '');
              }
              return HomePage(email: usuario.email ?? '');
            },
          );
        }

        return const LoginPage();
      },
    );
  }
}

// ---------- Confirmação de e-mail do cliente ----------
class VerificationEmailPage extends StatefulWidget {
  const VerificationEmailPage({super.key, required this.email});

  final String email;

  @override
  State<VerificationEmailPage> createState() => _VerificationEmailPageState();
}

class _VerificationEmailPageState extends State<VerificationEmailPage> {
  static const bordo = Color(0xFF49000E);
  bool enviando = false;
  bool verificando = false;

  Future<void> reenviarEmail() async {
    final usuario = FirebaseAuth.instance.currentUser;
    if (usuario == null) return;

    setState(() => enviando = true);
    try {
      await usuario.sendEmailVerification();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Novo e-mail de confirmação enviado.')),
      );
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      final mensagem = e.code == 'too-many-requests'
          ? 'Aguarde um pouco antes de solicitar outro e-mail.'
          : 'Não foi possível enviar o e-mail. Tente novamente.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(mensagem)),
      );
    } finally {
      if (mounted) setState(() => enviando = false);
    }
  }

  Future<void> verificarConfirmacao() async {
    final usuario = FirebaseAuth.instance.currentUser;
    if (usuario == null) return;

    setState(() => verificando = true);
    try {
      // Atualiza os dados do usuário após ele clicar no link do e-mail.
      await usuario.reload();

      // Força a renovação do token para atualizar a informação
      // email_verified que é utilizada pelas regras do Firestore.
      final usuarioAtualizado = FirebaseAuth.instance.currentUser;
      await usuarioAtualizado?.getIdToken(true);

      // Lê novamente o usuário depois da atualização do token.
      final usuarioVerificado = FirebaseAuth.instance.currentUser;
      if (!mounted) return;

      if (usuarioVerificado?.emailVerified == true) {
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (_) => const AuthGate()),
              (route) => false,
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Ainda não identificamos a confirmação. Abra o link enviado ao seu e-mail e tente novamente.',
            ),
          ),
        );
      }
    } on FirebaseAuthException {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Não foi possível verificar agora. Tente novamente.'),
        ),
      );
    } finally {
      if (mounted) setState(() => verificando = false);
    }
  }

  Future<void> sair() async {
    await FirebaseAuth.instance.signOut();
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const LoginPage()),
          (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFAF5F1),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Image.asset('assets/logo_login.png', width: 112, height: 112),
                  const SizedBox(height: 20),
                  const Icon(Icons.mark_email_unread_outlined, size: 58, color: bordo),
                  const SizedBox(height: 16),
                  const Text(
                    'Confirme seu e-mail',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: bordo),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Enviamos um link de confirmação para:',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    widget.email,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontWeight: FontWeight.bold, color: bordo),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Abra sua caixa de entrada, clique no link enviado pelo Firebase e depois volte aqui para confirmar. Se não encontrar, confira também a pasta de spam.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: verificando ? null : verificarConfirmacao,
                      icon: verificando
                          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : const Icon(Icons.verified_outlined),
                      label: const Text('Já confirmei meu e-mail'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: bordo,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: enviando ? null : reenviarEmail,
                    icon: enviando
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.email_outlined),
                    label: const Text('Reenviar e-mail de confirmação'),
                  ),
                  TextButton.icon(
                    onPressed: sair,
                    icon: const Icon(Icons.logout),
                    label: const Text('Sair da conta'),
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

// ---------- Login e cadastro ----------
class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  static const corBordo = Color(0xFF49000E);

  final nome = TextEditingController();
  final email = TextEditingController();
  final pass = TextEditingController();
  final confirmarPass = TextEditingController();
  final telefone = TextEditingController();
  final cpf = TextEditingController();

  String? error;
  bool ocultarSenha = true;
  bool ocultarConfirmacao = true;
  bool modoCadastro = false;
  bool carregando = false;

  @override
  void dispose() {
    nome.dispose();
    email.dispose();
    pass.dispose();
    confirmarPass.dispose();
    telefone.dispose();
    cpf.dispose();
    super.dispose();
  }

  bool _emailValido(String valor) {
    return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(valor);
  }

  bool _cpfValido(String valor) {
    final numeros = valor.replaceAll(RegExp(r'\D'), '');
    if (numeros.length != 11 ||
        RegExp(r'^(\d)\1{10}$').hasMatch(numeros)) {
      return false;
    }

    int calcularDigito(String base, int pesoInicial) {
      var soma = 0;
      for (var i = 0; i < base.length; i++) {
        soma += int.parse(base[i]) * (pesoInicial - i);
      }
      final resto = (soma * 10) % 11;
      return resto == 10 ? 0 : resto;
    }

    final primeiro = calcularDigito(numeros.substring(0, 9), 10);
    final segundo = calcularDigito(numeros.substring(0, 10), 11);
    return primeiro == int.parse(numeros[9]) &&
        segundo == int.parse(numeros[10]);
  }

  Future<void> enter() async {
    final emailDigitado = email.text.trim();

    if (!_emailValido(emailDigitado) || pass.text.length < 6) {
      setState(() => error = 'Informe um e-mail válido e uma senha com pelo menos 6 caracteres.');
      return;
    }

    setState(() {
      error = null;
      carregando = true;
    });

    try {
      await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: emailDigitado,
        password: pass.text,
      );

      if (!mounted) return;

      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const AuthGate()),
      );
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      setState(() {
        if (e.code == 'user-not-found' || e.code == 'invalid-credential') {
          error = 'E-mail ou senha incorretos.';
        } else if (e.code == 'wrong-password') {
          error = 'Senha incorreta.';
        } else if (e.code == 'invalid-email') {
          error = 'E-mail inválido.';
        } else if (e.code == 'too-many-requests') {
          error = 'Muitas tentativas. Aguarde um pouco e tente novamente.';
        } else {
          error = 'Não foi possível entrar. Tente novamente.';
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => error = 'Erro inesperado ao entrar.');
    } finally {
      if (mounted) setState(() => carregando = false);
    }
  }


  Future<void> criarConta() async {
    final nomeDigitado = nome.text.trim();
    final emailDigitado = email.text.trim();
    final telefoneNumeros = telefone.text.replaceAll(RegExp(r'\D'), '');
    final cpfNumeros = cpf.text.replaceAll(RegExp(r'\D'), '');

    if (nomeDigitado.length < 3) {
      setState(() => error = 'Informe seu nome completo.');
      return;
    }
    if (!_emailValido(emailDigitado)) {
      setState(() => error = 'Informe um e-mail válido.');
      return;
    }
    if (pass.text.length < 6) {
      setState(() => error = 'A senha deve ter pelo menos 6 caracteres.');
      return;
    }
    if (pass.text != confirmarPass.text) {
      setState(() => error = 'As senhas não coincidem.');
      return;
    }
    if (telefoneNumeros.length < 10 || telefoneNumeros.length > 11) {
      setState(() => error = 'Informe um telefone com DDD.');
      return;
    }
    if (!_cpfValido(cpfNumeros)) {
      setState(() => error = 'Confira o CPF informado.');
      return;
    }

    setState(() {
      error = null;
      carregando = true;
    });

    User? usuarioCriado;
    bool perfilSalvo = false;

    Future<void> limparContaCriada() async {
      if (usuarioCriado != null && !perfilSalvo) {
        try {
          await usuarioCriado.delete();
        } catch (_) {
// Evita deixar a limpeza interromper o tratamento do erro original.
        }
      }
    }

    try {
      final credential =
      await FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: emailDigitado,
        password: pass.text,
      );

      final usuario = credential.user;

      if (usuario == null) {
        throw Exception('Não foi possível identificar a conta criada.');
      }

      usuarioCriado = usuario;

      // Envia o link de confirmação antes de liberar o cadastro.
      await usuario.sendEmailVerification();

      final banco = FirebaseFirestore.instance;
      final referenciaCliente =
      banco.collection('clientes').doc(usuario.uid);

// O CPF é usado como identificador único do vínculo.
      final referenciaCpf =
      banco.collection('cpf_vinculos').doc(cpfNumeros);

      final lote = banco.batch();

      lote.set(referenciaCliente, {
        'uid': usuario.uid,
        'nome': nomeDigitado,
        'email': emailDigitado,
        'telefone': telefoneNumeros,
        'cpf': cpfNumeros,
        'tipoUsuario': 'cliente',
        'criadoEm': FieldValue.serverTimestamp(),
      });

      lote.set(referenciaCpf, {
        'uid': usuario.uid,
        'criadoEm': FieldValue.serverTimestamp(),
      });

      await lote.commit();

      perfilSalvo = true;

      if (!mounted) return;

      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const AuthGate()),
      );
    } on FirebaseAuthException catch (e) {
      await limparContaCriada();

      if (!mounted) return;

      setState(() {
        if (e.code == 'email-already-in-use') {
          error = 'Este e-mail já possui uma conta.';
        } else if (e.code == 'weak-password') {
          error = 'Escolha uma senha mais forte.';
        } else if (e.code == 'invalid-email') {
          error = 'E-mail inválido.';
        } else {
          error = 'Não foi possível criar a conta.';
        }
      });
    } on StateError catch (e) {
      await limparContaCriada();

      if (!mounted) return;

      setState(() {
        error = e.message == 'CPF_JA_CADASTRADO'
            ? 'Este CPF já possui um cadastro. Entre na sua conta.'
            : 'Não foi possível concluir o cadastro.';
      });
    } on FirebaseException catch (e) {
      await limparContaCriada();

      if (!mounted) return;

      setState(() {
        error = e.code == 'permission-denied'
            ? 'Não foi possível concluir o cadastro. Verifique se o CPF já possui cadastro ou se há algum bloqueio de segurança.'
            : 'Não foi possível salvar os dados. Tente novamente.';
      });
    } catch (_) {
      await limparContaCriada();

      if (!mounted) return;

      setState(() {
        error = 'Não foi possível concluir o cadastro. Tente novamente.';
      });
    } finally {
      if (mounted) {
        setState(() => carregando = false);
      }
    }
  }


  void alternarModo() {
    setState(() {
      modoCadastro = !modoCadastro;
      error = null;
    });
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: Theme.of(context).copyWith(
      colorScheme: ColorScheme.fromSeed(seedColor: corBordo)
          .copyWith(primary: corBordo, onPrimary: Colors.white),
    ),
    child: Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const SizedBox(height: 48),
            Center(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: Image.asset(
                  'assets/logo_login.png',
                  width: 112,
                  height: 112,
                  fit: BoxFit.contain,
                ),
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Studio Kell Napoleão',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: corBordo,
                fontSize: 28,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              modoCadastro
                  ? 'Crie sua conta para agendar'
                  : 'Agende sua micropigmentação',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 32),
            if (modoCadastro) ...[
              TextField(
                controller: nome,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.person_outline, color: corBordo),
                  labelText: 'Nome completo',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: email,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.email_outlined, color: corBordo),
                labelText: 'E-mail',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: pass,
              obscureText: ocultarSenha,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.lock_outline, color: corBordo),
                labelText: 'Senha',
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  color: corBordo,
                  tooltip: ocultarSenha ? 'Mostrar senha' : 'Ocultar senha',
                  icon: Icon(
                    ocultarSenha
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                  ),
                  onPressed: () =>
                      setState(() => ocultarSenha = !ocultarSenha),
                ),
              ),
            ),
            if (!modoCadastro)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: carregando
                      ? null
                      : () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => RecuperarSenhaPage(
                                emailInicial: email.text.trim(),
                              ),
                            ),
                          );
                        },
                  style: TextButton.styleFrom(
                    foregroundColor: corBordo,
                  ),
                  child: const Text('Esqueci minha senha'),
                ),
              ),
            if (modoCadastro) ...[
              const SizedBox(height: 12),
              TextField(
                controller: confirmarPass,
                obscureText: ocultarConfirmacao,
                decoration: InputDecoration(
                  prefixIcon:
                  const Icon(Icons.lock_reset_outlined, color: corBordo),
                  labelText: 'Confirmar senha',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    color: corBordo,
                    tooltip: ocultarConfirmacao
                        ? 'Mostrar senha'
                        : 'Ocultar senha',
                    icon: Icon(
                      ocultarConfirmacao
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                    ),
                    onPressed: () => setState(
                          () => ocultarConfirmacao = !ocultarConfirmacao,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: telefone,
                keyboardType: TextInputType.phone,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(11),
                ],
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.phone_outlined, color: corBordo),
                  labelText: 'Telefone com DDD',
                  hintText: 'Ex.: 92999999999',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: cpf,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(11),
                ],
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.badge_outlined, color: corBordo),
                  labelText: 'CPF',
                  hintText: 'Somente números',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  error!,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: carregando
                  ? null
                  : (modoCadastro ? criarConta : enter),
              style: FilledButton.styleFrom(
                backgroundColor: corBordo,
                foregroundColor: Colors.white,
              ),
              child: carregando
                  ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
                  : Text(modoCadastro ? 'Cadastrar' : 'Entrar'),
            ),
            TextButton(
              onPressed: carregando ? null : alternarModo,
              style: TextButton.styleFrom(foregroundColor: corBordo),
              child: Text(
                modoCadastro ? 'Já tenho uma conta' : 'Criar conta',
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

// ---------- Recuperação de senha ----------
class RecuperarSenhaPage extends StatefulWidget {
  final String emailInicial;

  const RecuperarSenhaPage({
    super.key,
    required this.emailInicial,
  });

  @override
  State<RecuperarSenhaPage> createState() => _RecuperarSenhaPageState();
}

class _RecuperarSenhaPageState extends State<RecuperarSenhaPage> {
  static const corBordo = Color(0xFF49000E);

  late final TextEditingController emailController;

  bool carregando = false;
  bool enviado = false;
  String? erro;

  @override
  void initState() {
    super.initState();
    emailController = TextEditingController(
      text: widget.emailInicial,
    );
  }

  @override
  void dispose() {
    emailController.dispose();
    super.dispose();
  }

  bool emailValido(String valor) {
    return RegExp(r'^[^@\\s]+@[^@\\s]+\\.[^@\\s]+
class HomePage extends StatefulWidget {
  final String email;
  const HomePage({super.key, required this.email});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  // Preserva a última aba mesmo se o AuthGate reconstruir a HomePage no Web.
  static int _ultimaAbaSelecionada = 0;
  int tab = _ultimaAbaSelecionada;

  void _selecionarAba(int indice) {
    setState(() {
      tab = indice;
      _ultimaAbaSelecionada = indice;
    });
  }
  ProcedureInfo? _procedimentoSelecionado;
  StreamSubscription<String>? _assinaturaToken;

  @override
  void initState() {
    super.initState();
    _configurarNotificacoes();
  }

  Future<void> _configurarNotificacoes() async {
    final usuario = FirebaseAuth.instance.currentUser;
    if (usuario == null) return;

    try {
      final messaging = FirebaseMessaging.instance;

      // Solicita autorização para exibir notificações no aparelho.
      final permissao = await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );

      if (permissao.authorizationStatus == AuthorizationStatus.denied) {
        return;
      }

      // Salva o token atual e acompanha futuras renovações do FCM.
      // Mantemos a API de token FCM porque o servidor planejado envia para
      // registration tokens. A migração para FID exige alterar também o Worker.
      // ignore: deprecated_member_use
      final token = await messaging.getToken();
      if (token != null && token.isNotEmpty) {
        await _salvarTokenNotificacao(usuario.uid, token);
      }

      await _assinaturaToken?.cancel();
      // ignore: deprecated_member_use
      _assinaturaToken = messaging.onTokenRefresh.listen((novoToken) {
        _salvarTokenNotificacao(usuario.uid, novoToken);
      });
    } catch (e) {
      // A falha de notificações não deve impedir o uso do aplicativo.
      debugPrint('Não foi possível configurar notificações: $e');
    }
  }

  Future<void> _salvarTokenNotificacao(String uid, String token) async {
    final plataforma = defaultTargetPlatform == TargetPlatform.iOS
        ? 'ios'
        : 'android';

    await FirebaseFirestore.instance
        .collection('tokens_notificacao')
        .doc(uid)
        .set({
      'uid': uid,
      'token': token,
      'plataforma': plataforma,
      'atualizadoEm': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  // Exibe os detalhes dentro da própria HomePage. Assim, o retorno do
  // navegador (Edge/PWA) e o botão Voltar não descartam a aba selecionada.
  void _abrirDetalheProcedimento(ProcedureInfo procedimento) {
    setState(() {
      tab = 1;
      _ultimaAbaSelecionada = 1;
      _procedimentoSelecionado = procedimento;
    });
  }

  void _fecharDetalheProcedimento() {
    if (!mounted || _procedimentoSelecionado == null) return;
    setState(() {
      _procedimentoSelecionado = null;
      tab = 1;
      _ultimaAbaSelecionada = 1;
    });
  }

  @override
  void dispose() {
    _assinaturaToken?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      ProfilePage(onAgendar: () => _selecionarAba(2)),
      ProceduresPage(onOpenDetail: _abrirDetalheProcedimento),
      BookPage(onBooked: () => _selecionarAba(3)),
      const MyBookingsPage(),
    ];
    return PopScope<void>(
      canPop: _procedimentoSelecionado == null,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _procedimentoSelecionado != null) {
          _fecharDetalheProcedimento();
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFFFAF5F1),
        appBar: _procedimentoSelecionado == null ? AppBar(
          backgroundColor: const Color(0xFFFAF5F1),
          foregroundColor: const Color(0xFF49000E),
          title: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: FirebaseAuth.instance.currentUser == null
                ? null
                : FirebaseFirestore.instance
                .collection('clientes')
                .doc(FirebaseAuth.instance.currentUser!.uid)
                .snapshots(),
            builder: (context, snapshot) {
              final nomeCompleto = snapshot.data?.data()?['nome'] as String? ?? '';
              final primeiroNome = nomeCompleto.trim().isEmpty
                  ? ''
                  : nomeCompleto.trim().split(RegExp(r'\s+')).first;
              final hora = DateTime.now().hour;
              final saudacao = hora < 12
                  ? 'Bom dia'
                  : hora < 18
                  ? 'Boa tarde'
                  : 'Boa noite';
              return Text(
                primeiroNome.isEmpty ? saudacao : '$saudacao, $primeiroNome!',
                style: const TextStyle(fontWeight: FontWeight.bold),
              );
            },
          ),
          actions: [
            IconButton(
              icon: const Icon(Icons.logout),
              onPressed: () async {
                await FirebaseAuth.instance.signOut();
                if (!context.mounted) return;
                Navigator.pushAndRemoveUntil(
                  context,
                  MaterialPageRoute(builder: (_) => const LoginPage()),
                      (route) => false,
                );
              },
            ),
          ],
        ) : null,
        body: _procedimentoSelecionado == null
            ? pages[tab]
            : ProcedureDetailPage(
          procedimento: _procedimentoSelecionado!,
          onBack: _fecharDetalheProcedimento,
        ),
        bottomNavigationBar: _procedimentoSelecionado == null ? NavigationBar(
          backgroundColor: const Color(0xFFFAF5F1),
          indicatorColor: const Color(0xFFD8B7A6),
          selectedIndex: tab,
          onDestinationSelected: _selecionarAba,
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined, color: Color(0xFF49000E)),
              label: 'Início',
            ),
            NavigationDestination(
              icon: Icon(Icons.auto_awesome_outlined, color: Color(0xFF49000E)),
              label: 'Procedimentos',
            ),
            NavigationDestination(
              icon: Icon(Icons.event_available, color: Color(0xFF49000E)),
              label: 'Agendar',
            ),
            NavigationDestination(
              icon: Icon(Icons.list_alt, color: Color(0xFF49000E)),
              label: 'Meus horários',
            ),
          ],
        ) : null,
      ),
    );
  }
}



// ---------- Guia de procedimentos para a cliente ----------
class ProceduresPage extends StatelessWidget {
  const ProceduresPage({super.key, required this.onOpenDetail});

  final ValueChanged<ProcedureInfo> onOpenDetail;

  static const bordo = Color(0xFF49000E);
  static const fundo = Color(0xFFFAF5F1);

  static const List<ProcedureInfo> procedimentos = [
    ProcedureInfo(
      titulo: 'Design Personalizado',
      resumo: 'Design de sobrancelhas pensado para valorizar seus traços e sua beleza natural.',
      imagem: 'assets/design_personalizado.jpeg',
      imagemAntesDepois: 'assets/ad_design_personalizado.jpeg',
      icone: Icons.auto_awesome_outlined,
      sobre:
      'O design personalizado considera o formato do rosto, as características naturais das sobrancelhas e o resultado desejado. O desenho é planejado individualmente para valorizar a harmonia facial, respeitando o formato e a expressão de cada pessoa.',
      indicado:
      'Pode ser indicado para quem deseja organizar, definir ou harmonizar o formato das sobrancelhas sem recorrer à micropigmentação. O desenho é ajustado conforme a avaliação individual.',
      cuidadosAntes: [
        'Se possível, evite retirar os pelos da região antes da avaliação para permitir observar o formato natural.',
        'Informe se possui alergias ou sensibilidade a cosméticos utilizados na região.',
        'Avise a profissional sobre irritações, feridas ou alterações na pele das sobrancelhas.',
      ],
      cuidadosDepois: [
        'Evite esfregar a região logo após o procedimento.',
        'Siga as orientações recebidas para higienizar e cuidar da pele.',
        'Caso surja irritação persistente ou reação inesperada, procure orientação profissional.',
      ],
      cicatrizacao:
      'O design não é um procedimento de implantação de pigmento. A pele pode apresentar sensibilidade passageira, dependendo dos produtos e técnicas utilizados.',
      alertas:
      'Informe previamente sobre alergias, sensibilidades ou condições de pele. Se houver irritação intensa ou persistente, procure orientação de saúde.',
    ),
    ProcedureInfo(
      titulo: 'Design Personalizado com Henna',
      resumo: 'Design de sobrancelhas com aplicação de henna para realçar e preencher visualmente.',
      imagem: 'assets/design_personalizado_henna.jpeg',
      icone: Icons.brush_outlined,
      sobre:
      'O design personalizado com henna combina o mapeamento das sobrancelhas com a aplicação de henna para criar um efeito de preenchimento e realce temporário. A tonalidade e o desenho são escolhidos considerando os traços e a preferência de cada pessoa.',
      indicado:
      'Pode ser uma opção para quem deseja visualizar as sobrancelhas mais definidas e preenchidas por um período temporário. A intensidade e a duração do efeito variam conforme a pele, os cuidados e o produto utilizado.',
      cuidadosAntes: [
        'Informe se já teve alergia ou reação a henna, tinturas ou cosméticos.',
        'Avise a profissional sobre sensibilidades, irritações ou lesões na região.',
        'Siga as orientações recebidas antes da aplicação e não utilize produtos na região sem recomendação.',
      ],
      cuidadosDepois: [
        'Evite esfregar ou lavar excessivamente a região logo após a aplicação, conforme orientação profissional.',
        'Evite produtos oleosos ou esfoliantes diretamente nas sobrancelhas para não acelerar a remoção do efeito.',
        'Não reaplique o produto se houver coceira, vermelhidão ou irritação.',
      ],
      cicatrizacao:
      'A henna colore temporariamente os pelos e pode deixar uma marca superficial na pele. A intensidade diminui gradualmente com a renovação natural da pele e a higienização.',
      alertas:
      'A henna pode causar reações alérgicas. Informe qualquer histórico de alergia e interrompa o uso se houver coceira, ardência, inchaço ou vermelhidão. Reações importantes precisam de avaliação de saúde.',
    ),
    ProcedureInfo(
      titulo: 'Brow Lamination',
      resumo: 'Alinhamento e realce dos fios das sobrancelhas, com duas opções de acabamento.',
      imagem: 'assets/brow_lamination.jpeg',
      icone: Icons.auto_awesome,
      sobre: 'Brow Lamination é um procedimento estético que trabalha o alinhamento e a direção dos fios das sobrancelhas, criando uma aparência mais organizada e volumosa. O resultado e a indicação dependem da avaliação dos fios e da pele.',
      indicado: 'Pode ser uma opção para quem deseja alinhar os fios e obter uma aparência mais preenchida. A profissional deve avaliar a região e a condição dos fios antes da realização.',
      cuidadosAntes: [
        'Informe se possui alergias ou sensibilidade a cosméticos e produtos utilizados na região.',
        'Avise a profissional sobre irritações, feridas ou alterações na pele das sobrancelhas.',
        'Informe se realizou recentemente outro procedimento na região.',
      ],
      cuidadosDepois: [
        'Siga as orientações específicas da profissional sobre higienização e cuidados com os fios.',
        'Evite esfregar ou manipular excessivamente as sobrancelhas logo após o procedimento.',
        'Suspenda o uso de produtos que causem irritação e procure orientação se houver reação.',
      ],
      cicatrizacao: 'Não é um procedimento de implantação de pigmento. Pode ocorrer sensibilidade passageira, e a aparência dos fios muda gradualmente conforme os cuidados e o crescimento natural.',
      alertas: 'Os produtos utilizados podem causar irritação ou reação alérgica. Informe seu histórico de alergias e procure orientação de saúde se houver inchaço importante, ardência intensa ou sintomas persistentes.',
      variacoes: [
        ProcedureInfo(
          titulo: 'Brow + Henna',
          resumo: 'Brow Lamination com realce temporário da cor por meio da henna.',
          imagem: '',
          icone: Icons.brush_outlined,
          sobre: 'Esta opção combina o alinhamento dos fios do Brow Lamination com a aplicação de henna para acrescentar cor e criar uma aparência visualmente mais preenchida. O desenho e a tonalidade são definidos conforme a avaliação e a preferência da cliente.',
          indicado: 'Pode ser indicada para quem deseja alinhar os fios e acrescentar um efeito de preenchimento e definição temporária com henna.',
          cuidadosAntes: [
            'Informe se já teve alergia ou reação a henna, tinturas ou cosméticos.',
            'Avise a profissional sobre sensibilidades, irritações ou lesões na região.',
            'Informe se realizou recentemente outro procedimento nas sobrancelhas.',
          ],
          cuidadosDepois: [
            'Evite esfregar ou lavar excessivamente a região logo após a aplicação, conforme orientação profissional.',
            'Evite produtos oleosos ou esfoliantes diretamente nas sobrancelhas enquanto desejar preservar o efeito da henna.',
            'Não reaplique produtos se houver coceira, vermelhidão ou irritação.',
          ],
          cicatrizacao: 'A henna proporciona coloração temporária aos pelos e pode deixar uma marca superficial na pele. A intensidade diminui gradualmente com a renovação natural da pele e a higienização.',
          alertas: 'A henna e os demais cosméticos podem causar reações alérgicas. Informe qualquer histórico de alergia e procure orientação se houver coceira, ardência, inchaço ou vermelhidão persistente.',
        ),
        ProcedureInfo(
          titulo: 'Brow + Coloração',
          resumo: 'Brow Lamination com coloração dos fios para realçar a tonalidade.',
          imagem: '',
          icone: Icons.color_lens_outlined,
          sobre: 'Esta opção combina o alinhamento dos fios do Brow Lamination com a aplicação de coloração específica para sobrancelhas. A cor é escolhida para harmonizar com os fios e o resultado desejado.',
          indicado: 'Pode ser uma opção para quem deseja alinhar os fios e realçar ou uniformizar visualmente sua tonalidade. A escolha do produto e da cor depende da avaliação profissional.',
          cuidadosAntes: [
            'Informe se já teve alergia ou reação a tinturas, colorações ou cosméticos.',
            'Avise a profissional sobre sensibilidades, irritações ou lesões na região.',
            'Siga as orientações sobre teste de sensibilidade e preparo indicadas para o produto utilizado.',
          ],
          cuidadosDepois: [
            'Evite esfregar ou lavar excessivamente a região logo após o procedimento, conforme orientação profissional.',
            'Utilize somente produtos de cuidado indicados para a região.',
            'Não reaplique a coloração se houver coceira, ardência, vermelhidão ou irritação.',
          ],
          cicatrizacao: 'A coloração realça temporariamente os fios e sua intensidade diminui gradualmente. A duração varia conforme o produto, os fios e os cuidados realizados.',
          alertas: 'Produtos de coloração podem provocar reações alérgicas. Utilize apenas produtos apropriados para sobrancelhas, seguindo as instruções do fabricante e da profissional. Reações importantes ou persistentes precisam de avaliação de saúde.',
        ),
      ],
    ),
    ProcedureInfo(
      titulo: 'Micropigmentação Nanoblading',
      resumo: 'Técnica de desenho de fios para efeito delicado nas sobrancelhas.',
      imagem: 'assets/micro_nano.png',
      imagemAntesDepois: 'assets/ad_nanoblanding.jpeg',
      icone: Icons.draw_outlined,
      sobre:
      'Nanoblading é uma técnica de micropigmentação de sobrancelhas que '
          'busca reproduzir visualmente fios delicados. O desenho, a técnica e '
          'a possibilidade de realização dependem da avaliação da pele e das características da região.',
      indicado:
      'Pode ser considerada por quem deseja um efeito de fios e maior definição. '
          'Nem todos os tipos de pele ou condições da região são adequados para a técnica.',
      cuidadosAntes: [
        'Converse sobre o resultado esperado e mostre referências realistas.',
        'Informe alergias, sensibilidades, condições de saúde e medicamentos em uso.',
        'Evite a sessão se a pele estiver irritada, lesionada ou com inflamação.',
        'Siga as recomendações individuais da profissional.',
      ],
      cuidadosDepois: [
        'Siga a rotina de limpeza indicada e mantenha a região protegida conforme orientação.',
        'Não esfregue, coce ou retire crostas.',
        'Evite maquiagem, cosméticos não autorizados e exposição solar intensa durante a recuperação.',
        'Evite piscina, sauna e suor excessivo até receber liberação da profissional.',
      ],
      cicatrizacao:
      'A definição dos fios e a intensidade do pigmento podem mudar ao longo da cicatrização. '
          'O resultado varia de pessoa para pessoa e deve ser acompanhado na revisão.',
      alertas:
      'A avaliação profissional é importante para decidir se a técnica é apropriada. '
          'Sinais como dor crescente, vermelhidão intensa, secreção ou febre exigem orientação de saúde.',
    ),

    ProcedureInfo(
      titulo: 'Micropigmentação Shadow',
      resumo: 'Efeito sombreado para sobrancelhas mais preenchidas e definidas.',
      imagem: 'assets/micro_shadow.jpeg',
      imagemAntesDepois: 'assets/ad_shadow.jpeg',
      icone: Icons.brush,
      sobre:
      'A micropigmentação Shadow cria um efeito de sombra suave nas sobrancelhas, '
          'proporcionando preenchimento, definição e destaque. A intensidade e o desenho '
          'são personalizados conforme as características da pele e o resultado desejado.',
      indicado:
      'Pode ser indicada para quem deseja sobrancelhas com aparência mais preenchida '
          'e definida, com efeito semelhante ao de uma maquiagem suave. A indicação depende '
          'da avaliação individual da profissional.',
      cuidadosAntes: [
        'Converse sobre o formato, a intensidade e o resultado esperado.',
        'Informe alergias, sensibilidades, condições de saúde e medicamentos em uso.',
        'Evite realizar o procedimento se a pele estiver irritada, lesionada ou inflamada.',
        'Siga as recomendações individuais da profissional antes da sessão.',
      ],
      cuidadosDepois: [
        'Siga a rotina de higienização e os cuidados indicados pela profissional.',
        'Não esfregue, coce ou retire possíveis crostas da região.',
        'Evite maquiagem e produtos não autorizados durante a recuperação.',
        'Evite exposição solar intensa, piscina, sauna e suor excessivo até receber liberação.',
      ],
      cicatrizacao:
      'A cor e a intensidade do sombreado podem mudar durante a cicatrização. '
          'O resultado final aparece gradualmente e varia conforme a pele e os cuidados realizados.',
      alertas:
      'A avaliação profissional é importante para verificar se a técnica é adequada. '
          'Dor crescente, vermelhidão intensa, secreção ou febre exigem orientação de saúde.',
    ),
    ProcedureInfo(
      titulo: 'Micropigmentação Shadow Line',
      resumo: 'Combinação de fios e sombreado para sobrancelhas definidas e naturais.',
      imagem: 'assets/micro_shadow_line.jpeg',
      icone: Icons.brush,
      sobre:
      'A Shadow Line combina o desenho de fios com um efeito sombreado, unindo '
          'naturalidade e preenchimento. A combinação busca criar dimensão e definição '
          'nas sobrancelhas, respeitando o formato do rosto e as características individuais.',
      indicado:
      'Pode ser considerada por quem deseja unir a aparência de fios desenhados '
          'a um preenchimento suave. A escolha da técnica e do resultado depende de avaliação individual.',
      cuidadosAntes: [
        'Converse sobre o desenho dos fios, o efeito sombreado e o resultado esperado.',
        'Informe alergias, sensibilidades, condições de saúde e medicamentos em uso.',
        'Evite realizar o procedimento se a pele estiver irritada, lesionada ou inflamada.',
        'Siga as recomendações individuais da profissional antes da sessão.',
      ],
      cuidadosDepois: [
        'Siga a rotina de higienização e os cuidados indicados pela profissional.',
        'Não esfregue, coce ou retire possíveis crostas da região.',
        'Evite maquiagem e produtos não autorizados durante a recuperação.',
        'Evite exposição solar intensa, piscina, sauna e suor excessivo até receber liberação.',
      ],
      cicatrizacao:
      'O desenho dos fios e a intensidade do sombreado podem mudar durante a cicatrização. '
          'O resultado final aparece gradualmente e varia conforme a pele e os cuidados realizados.',
      alertas:
      'A avaliação profissional é importante para verificar se a técnica é adequada. '
          'Dor crescente, vermelhidão intensa, secreção ou febre exigem orientação de saúde.',
    ),
    ProcedureInfo(
      titulo: 'Revitalização Labial',
      resumo: 'Realce da aparência natural dos lábios, com foco em viço e uniformidade.',
      imagem: 'assets/micro_revitalizacao.jpeg',
      icone: Icons.face_retouching_natural,
      sobre:
      'A revitalização labial é um procedimento estético voltado a melhorar a aparência dos lábios, valorizando seu aspecto natural. A técnica e os produtos utilizados devem ser definidos conforme avaliação individual. '
          'O cliente poderá escolher a cor que desejar.',
      indicado:
      'Pode ser considerada por quem deseja melhorar a aparência dos lábios, buscando mais viço e uniformidade. A indicação depende da avaliação profissional.',
      cuidadosAntes: [
        'Informe alergias, sensibilidades, condições de saúde e medicamentos em uso.',
        'Comunique se possui histórico de herpes labial ou reações anteriores na região.',
        'Não realize o procedimento se houver feridas, bolhas ou irritação ativa.',
        'Siga as orientações individuais da profissional antes da sessão.',
      ],
      cuidadosDepois: [
        'Siga as orientações de higienização e hidratação fornecidas pela profissional.',
        'Evite tocar, esfregar ou manipular excessivamente os lábios.',
        'Utilize somente produtos autorizados durante a recuperação.',
        'Evite exposição solar intensa e outros fatores irritantes conforme orientação.',
      ],
      cicatrizacao:
      'A recuperação depende da técnica e dos produtos utilizados. Podem ocorrer alterações temporárias na aparência e sensibilidade dos lábios.',
      alertas:
      'A avaliação profissional é indispensável para verificar a adequação do procedimento. Dor intensa, inchaço importante, bolhas ou secreção precisam de avaliação de saúde.',
    ),
    ProcedureInfo(
      titulo: 'Neutralização Labial',
      resumo: 'Técnica de micropigmentação para equilibrar visualmente a tonalidade dos lábios.',
      imagem: 'assets/micro_neutralizacao.jpeg',
      imagemAntesDepois: 'assets/ad_neutralizacao.jpeg',
      icone: Icons.palette_outlined,
      sobre:
      'A neutralização labial é uma técnica de micropigmentação que busca equilibrar visualmente tonalidades dos lábios por meio de pigmentos escolhidos conforme as características individuais. O planejamento considera a tonalidade natural e o resultado possível.',
      indicado:
      'Pode ser considerada por quem deseja suavizar diferenças de tonalidade ou equilibrar visualmente a cor dos lábios. A indicação e o planejamento dependem de avaliação individual.',
      cuidadosAntes: [
        'Informe se possui histórico de herpes labial, alergias ou reações anteriores.',
        'Comunique condições de saúde e medicamentos em uso.',
        'Não realize a sessão se houver feridas, bolhas ou irritação ativa nos lábios.',
        'Converse sobre expectativas e resultados possíveis com a profissional.',
      ],
      cuidadosDepois: [
        'Siga cuidadosamente as orientações de higienização e hidratação.',
        'Não retire crostas nem manipule a região.',
        'Evite batons e produtos não autorizados durante a recuperação.',
        'Evite sol intenso, piscina, sauna e atrito conforme orientação profissional.',
      ],
      cicatrizacao:
      'A tonalidade pode apresentar mudanças durante a cicatrização. O resultado final aparece gradualmente e pode exigir avaliação de retoque.',
      alertas:
      'A neutralização não garante uma tonalidade específica em todos os casos. Histórico de herpes, alterações na pele e outras condições devem ser avaliados antes do procedimento.',
    ),
    ProcedureInfo(
      titulo: 'Efeito batom',
      resumo: 'Realce da tonalidade e do contorno dos lábios.',
      imagem: 'assets/micro_labial.png',
      imagemAntesDepois: 'assets/ad_efeitobatom.jpeg',
      icone: Icons.face_3_outlined,
      sobre:
      'A micropigmentação labial é um procedimento estético que utiliza '
          'pigmentos para valorizar a tonalidade e a aparência dos lábios. '
          'A escolha da cor e da técnica deve considerar o tom natural, a pele e o resultado desejado. '
          'O cliente poderá escolher a cor que desejar.',
      indicado:
      'Para quem deseja dar mais cor, definição e aparência de lábios maquiados como se estivesse usando batom'
          'uniformizar visualmente a tonalidade. A avaliação individual é indispensável.',
      cuidadosAntes: [
        'Informe se já teve herpes labial, alergias, irritações ou qualquer reação anterior na região.',
        'Informe à profissional sobre medicamentos em uso e condições de saúde.',
        'Não realize a sessão se houver feridas, bolhas ou irritação ativa nos lábios.',
        'Siga as orientações específicas fornecidas antes do atendimento.',
      ],
      cuidadosDepois: [
        'Higienize e hidrate os lábios somente conforme a orientação profissional.',
        'Não puxe pelinhas nem remova crostas.',
        'Evite batons e produtos não autorizados durante a recuperação.',
        'Evite sol intenso, piscina, sauna e atrito na região enquanto cicatriza.',
      ],
      cicatrizacao:
      'É possível ocorrer sensibilidade, inchaço leve e mudança temporária na intensidade da cor. '
          'A tonalidade final aparece gradualmente, conforme a pele se recupera.',
      alertas:
      'Se você tem histórico de herpes labial, converse com a profissional antes de agendar para receber orientação adequada. '
          'Bolhas, dor importante, secreção ou piora dos sintomas precisam de avaliação de saúde.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        const Text(
          'Conheça nossos procedimentos',
          style: TextStyle(
            color: bordo,
            fontSize: 23,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Informações para você conhecer as técnicas, entender os cuidados '
              'e chegar mais preparada à sua avaliação.',
          style: TextStyle(height: 1.4),
        ),
        const SizedBox(height: 18),
        for (final procedimento in procedimentos) ...[
          if (procedimento.titulo == 'Design Personalizado')
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text(
                'Sobrancelhas',
                style: TextStyle(
                  color: bordo,
                  fontSize: 19,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          if (procedimento.titulo == 'Revitalização Labial')
            const Padding(
              padding: EdgeInsets.only(top: 10, bottom: 12),
              child: Text(
                'Lábios',
                style: TextStyle(
                  color: bordo,
                  fontSize: 19,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          if (procedimento.variacoes.isEmpty)
            Card(
              color: Colors.white,
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: Color(0xFFEDE5E1)),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => onOpenDetail(procedimento),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      height: 185,
                      width: double.infinity,
                      child: ClipRect(
                        child: Transform.scale(
                          scale: procedimento.imagem == 'assets/brow_lamination.jpeg' ? 1.35 : 1.0,
                          alignment: procedimento.imagem == 'assets/brow_lamination.jpeg'
                              ? const Alignment(0, 0.5)
                              : Alignment.topCenter,                          child: Image.asset(
                          procedimento.imagem,
                          fit: BoxFit.cover,
                          alignment:
                          (procedimento.imagem == 'assets/micro_nano.png' ||
                              procedimento.imagem == 'assets/micro_sobrancelhas.png')
                              ? const Alignment(0, -0.45)
                              : Alignment.center,
                          errorBuilder: (_, _, _) => Container(
                            color: const Color(0xFFF2E3DA),
                            child: Icon(procedimento.icone, size: 58, color: bordo),
                          ),
                        ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(15, 13, 15, 15),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  procedimento.titulo,
                                  style: const TextStyle(
                                    color: bordo,
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 5),
                                Text(procedimento.resumo,
                                    style: const TextStyle(height: 1.35)),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          const Icon(Icons.chevron_right, color: bordo),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            Card(
              color: Colors.white,
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: Color(0xFFEDE5E1)),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    height: 185,
                    width: double.infinity,
                    child: Image.asset(
                      procedimento.imagem,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Container(
                        color: const Color(0xFFF2E3DA),
                        child: Icon(procedimento.icone, size: 58, color: bordo),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(15, 13, 15, 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          procedimento.titulo,
                          style: const TextStyle(
                            color: bordo,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(procedimento.resumo,
                            style: const TextStyle(height: 1.35)),
                        const SizedBox(height: 12),
                        const Text(
                          'Escolha o acabamento:',
                          style: TextStyle(
                            color: bordo,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  for (final variacao in procedimento.variacoes)
                    ListTile(
                      contentPadding:
                      const EdgeInsets.symmetric(horizontal: 15, vertical: 2),
                      leading: Icon(variacao.icone, color: bordo),
                      title: Text(
                        variacao.titulo,
                        style: const TextStyle(
                          color: bordo,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      subtitle: Text(variacao.resumo),
                      trailing: const Icon(Icons.chevron_right, color: bordo),
                      onTap: () => onOpenDetail(variacao),
                    ),
                  const SizedBox(height: 6),
                ],
              ),
            ),
        ],
        const SizedBox(height: 4),
        const Text(
          'As informações são gerais e não substituem a avaliação individual '
              'nem as orientações passadas pela profissional.',
          style: TextStyle(
            color: Colors.black54,
            fontSize: 12,
            height: 1.4,
          ),
        ),
      ],
    );
  }
}

class ProcedureInfo {
  final String titulo;
  final String resumo;
  final String imagem;
  final String? imagemAntesDepois;
  final IconData icone;
  final String sobre;
  final String indicado;
  final List<String> cuidadosAntes;
  final List<String> cuidadosDepois;
  final String cicatrizacao;
  final String alertas;
  final List<ProcedureInfo> variacoes;

  const ProcedureInfo({
    required this.titulo,
    required this.resumo,
    required this.imagem,
    this.imagemAntesDepois,
    required this.icone,
    required this.sobre,
    required this.indicado,
    required this.cuidadosAntes,
    required this.cuidadosDepois,
    required this.cicatrizacao,
    required this.alertas,
    this.variacoes = const [],
  });
}

class ProcedureDetailPage extends StatelessWidget {
  const ProcedureDetailPage({
    super.key,
    required this.procedimento,
    required this.onBack,
  });

  final ProcedureInfo procedimento;
  final VoidCallback onBack;
  static const bordo = Color(0xFF49000E);

  Widget _secao(String titulo, String texto, IconData icone) {
    return Card(
      color: Colors.white,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 11),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xFFEDE5E1)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icone, color: bordo, size: 21),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    titulo,
                    style: const TextStyle(
                      color: bordo,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 9),
            Text(texto, style: const TextStyle(height: 1.45)),
          ],
        ),
      ),
    );
  }

  Widget _lista(String titulo, List<String> itens, IconData icone) {
    return Card(
      color: Colors.white,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 11),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xFFEDE5E1)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icone, color: bordo, size: 21),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    titulo,
                    style: const TextStyle(
                      color: bordo,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final item in itens)
              Padding(
                padding: const EdgeInsets.only(top: 7),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: Icon(Icons.circle, size: 6, color: bordo),
                    ),
                    const SizedBox(width: 9),
                    Expanded(child: Text(item, style: const TextStyle(height: 1.4))),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _imagemAntesDepois(String caminho) {
    return Card(
      color: Colors.white,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 11),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xFFEDE5E1)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.compare_outlined, color: bordo, size: 21),
                SizedBox(width: 9),
                Expanded(
                  child: Text(
                    'Antes e depois',
                    style: TextStyle(
                      color: bordo,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.asset(
                caminho,
                width: double.infinity,
                height: 280,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => Container(
                  width: double.infinity,
                  height: 180,
                  alignment: Alignment.center,
                  color: const Color(0xFFF2E3DA),
                  child: const Text(
                    'Não foi possível carregar a imagem.',
                    style: TextStyle(color: bordo),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _informacoesRetoque() {
    final titulo = procedimento.titulo.toLowerCase();

    if (titulo.contains('nanoblading') ||
        titulo.contains('micropigmentação shadow')) {
      return _secao(
        'Informações sobre retoques',
        'Até 60 dias: R\$ 150,00\nAté 1 ano: R\$ 200,00',
        Icons.autorenew,
      );
    }

    if (titulo.contains('neutralização labial')) {
      return _secao(
        'Informações sobre retoques',
        'Após a primeira sessão, as próximas sessões possuem valores especiais.\n'
            'De 30 a 40 dias: R\$ 100,00\n'
            'Até 60 dias: R\$ 150,00\n'
            'Até 1 ano: R\$ 170,00',
        Icons.autorenew,
      );
    }

    if (titulo.contains('revitalização labial') ||
        titulo.contains('efeito batom')) {
      return _secao(
        'Informações sobre retoques',
        'Valor do retoque: R\$ 200,00',
        Icons.autorenew,
      );
    }

    return _secao(
      'Informações sobre retoques',
      'Para valores de retoque, consulte a Kell.',
      Icons.info_outline,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFAF5F1),
      appBar: AppBar(
        backgroundColor: const Color(0xFFFAF5F1),
        foregroundColor: bordo,
        leading: IconButton(
          tooltip: 'Voltar',
          icon: const Icon(Icons.arrow_back),
          onPressed: onBack,
        ),
        title: const Text('Detalhes do procedimento'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          if (procedimento.imagem.isNotEmpty) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(17),
              child: ClipRect(
                child: Transform.scale(
                  scale: procedimento.imagem == 'assets/brow_lamination.jpeg' ? 1.35 : 1.0,
                  alignment: Alignment.topCenter,
                  child: Image.asset(
                    procedimento.imagem,
                    height: 225,
                    width: double.infinity,
                    fit: BoxFit.cover,
                    alignment:
                    (procedimento.imagem == 'assets/micro_nano.png' ||
                        procedimento.imagem == 'assets/micro_sobrancelhas.png')
                        ? const Alignment(0, -0.45)
                        : Alignment.center,
                    errorBuilder: (_, _, _) => Container(
                      height: 225,
                      color: const Color(0xFFF2E3DA),
                      child: Icon(procedimento.icone, size: 70, color: bordo),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],
          Text(
            procedimento.titulo,
            style: const TextStyle(
              color: bordo,
              fontSize: 22,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 12),
          if (procedimento.imagemAntesDepois != null) ...[
            _imagemAntesDepois(procedimento.imagemAntesDepois!),
          ],
          _informacoesRetoque(),
          _secao('O que é', procedimento.sobre, Icons.info_outline),
          _secao('Para quem pode ser indicado', procedimento.indicado, Icons.favorite_border),
          _lista('Cuidados antes da sessão', procedimento.cuidadosAntes, Icons.checklist),
          _lista('Cuidados depois da sessão', procedimento.cuidadosDepois, Icons.spa_outlined),
          _secao('Cicatrização e resultado', procedimento.cicatrizacao, Icons.hourglass_bottom),
          _secao('Atenção e precauções', procedimento.alertas, Icons.health_and_safety_outlined),
          const SizedBox(height: 5),
          const Text(
            'Cada pele reage de uma forma. A avaliação e as orientações '
                'individuais da profissional devem prevalecer. Este guia é informativo '
                'e não substitui orientação médica.',
            style: TextStyle(color: Colors.black54, fontSize: 12, height: 1.4),
          ),
        ],
      ),
    );
  }
}

// ---------- Painel administrativo ----------
class AdminHomePage extends StatefulWidget {
  const AdminHomePage({super.key});

  @override
  State<AdminHomePage> createState() => _AdminHomePageState();
}

class _AdminHomePageState extends State<AdminHomePage> {
  static const bordo = Color(0xFF49000E);
  static const fundo = Color(0xFFFAF5F1);

  static const Map<String, String> nomesAbas = {
    'inicio': 'Início',
    'agenda': 'Agenda',
    'calendario': 'Calendário',
    'bloqueios': 'Bloqueios',
    'remarcar': 'Remarcações',
    'clientes': 'Clientes',
    'servicos': 'Serviços',
    'financeiro': 'Financeiro',
  };

  static const Map<String, IconData> iconesAbas = {
    'inicio': Icons.home_outlined,
    'agenda': Icons.calendar_month_outlined,
    'calendario': Icons.calendar_view_week_outlined,
    'bloqueios': Icons.block_outlined,
    'remarcar': Icons.event_repeat_outlined,
    'clientes': Icons.people_outline,
    'servicos': Icons.design_services_outlined,
    'financeiro': Icons.account_balance_wallet_outlined,
  };

  static const List<String> atalhosPadrao = [
    'calendario', 'bloqueios', 'remarcar',
  ];

  List<String> atalhos = List<String>.from(atalhosPadrao);
  String abaAtual = 'calendario';
  bool carregandoPreferencias = true;
  bool salvandoPreferencias = false;

  DocumentReference<Map<String, dynamic>> get _adminRef {
    final uid = FirebaseAuth.instance.currentUser!.uid;
    return FirebaseFirestore.instance.collection('administradores').doc(uid);
  }

  @override
  void initState() {
    super.initState();
    _carregarPreferencias();
  }

  Future<void> _carregarPreferencias() async {
    try {
      final doc = await _adminRef.get();
      final valor = doc.data()?['atalhosPainel'];
      if (valor is List) {
        final validos = valor.whereType<String>()
            .where(nomesAbas.containsKey).toSet().toList();
        if (validos.isNotEmpty && validos.length <= 5) {
          atalhos = validos;
          if (!atalhos.contains(abaAtual)) abaAtual = atalhos.first;
        }
      }
    } catch (e) {
      debugPrint('Não foi possível carregar os atalhos do painel: $e');
    } finally {
      if (mounted) setState(() => carregandoPreferencias = false);
    }
  }

  Future<void> _salvarPreferencias(List<String> novosAtalhos) async {
    if (novosAtalhos.isEmpty || novosAtalhos.length > 5 ||
        novosAtalhos.toSet().length != novosAtalhos.length) {
      return;
    }
    setState(() => salvandoPreferencias = true);
    try {
      await _adminRef.set({'atalhosPainel': novosAtalhos}, SetOptions(merge: true));
      if (!mounted) return;
      setState(() {
        atalhos = List<String>.from(novosAtalhos);
        if (!atalhos.contains(abaAtual)) abaAtual = atalhos.first;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Atalhos salvos com sucesso.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Não foi possível salvar as configurações. Confira as regras do Firestore.')),
      );
    } finally {
      if (mounted) setState(() => salvandoPreferencias = false);
    }
  }

  Widget _pagina(String id) {
    switch (id) {
      case 'inicio': return const AdminDashboardPage();
      case 'agenda': return const AdminBookingsPage();
      case 'calendario': return const AdminCalendarPage();
      case 'bloqueios': return const AdminBlocksPage();
      case 'remarcar': return const AdminReschedulePage();
      case 'clientes': return const AdminClientsPage();
      case 'servicos': return const AdminServicesPage();
      case 'financeiro': return const AdminFinancePage();
      case 'configuracoes':
        return AdminSettingsPage(
          selecionados: atalhos,
          salvando: salvandoPreferencias,
          onSalvar: _salvarPreferencias,
        );
      default: return const AdminDashboardPage();
    }
  }

  void _abrirAba(String id) {
    Navigator.of(context).pop();
    setState(() => abaAtual = id);
  }

  Future<void> sair() async {
    await FirebaseAuth.instance.signOut();
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const LoginPage()),
          (route) => false,
    );
  }

  Widget _iconeComContador(String id) {
    final icone = Icon(iconesAbas[id] ?? Icons.circle_outlined, color: bordo);
    if (id != 'remarcar') return icone;
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('solicitacoes_remarcacao')
          .where('status', isEqualTo: 'aguardando_admin').snapshots(),
      builder: (context, snapshot) {
        final quantidade = snapshot.data?.docs.length ?? 0;
        return Badge(
          isLabelVisible: quantidade > 0,
          label: Text(quantidade > 99 ? '99+' : '$quantidade'),
          backgroundColor: Colors.red.shade700,
          child: icone,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: fundo,
      appBar: AppBar(
        backgroundColor: fundo,
        foregroundColor: bordo,
        leading: Builder(
          builder: (context) => IconButton(
            tooltip: 'Abrir menu',
            icon: const Icon(Icons.menu),
            onPressed: () => Scaffold.of(context).openDrawer(),
          ),
        ),
        title: const Text('Studio Kell Napoleão',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
        actions: [
          IconButton(tooltip: 'Sair', onPressed: sair, icon: const Icon(Icons.logout)),
        ],
      ),
      drawer: Drawer(
        backgroundColor: fundo,
        child: SafeArea(
          child: Column(
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(20, 24, 16, 20),
                color: const Color(0xFFF2E3DA),
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.spa_outlined, color: bordo, size: 34),
                    SizedBox(height: 10),
                    Text('Studio Kell Napoleão', style: TextStyle(color: bordo, fontSize: 18, fontWeight: FontWeight.bold)),
                    Text('Painel administrativo', style: TextStyle(color: bordo)),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  children: [
                    for (final id in nomesAbas.keys)
                      ListTile(
                        leading: Icon(iconesAbas[id], color: bordo),
                        title: Text(nomesAbas[id]!),
                        selected: abaAtual == id,
                        selectedTileColor: const Color(0xFFD8B7A6).withValues(alpha: .35),
                        trailing: id == 'remarcar'
                            ? StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                          stream: FirebaseFirestore.instance.collection('solicitacoes_remarcacao').where('status', isEqualTo: 'aguardando_admin').snapshots(),
                          builder: (context, snap) {
                            final n = snap.data?.docs.length ?? 0;
                            return n == 0 ? const SizedBox.shrink() : Badge(label: Text('$n'));
                          },
                        )
                            : null,
                        onTap: () => _abrirAba(id),
                      ),
                    const Divider(),
                    ListTile(
                      leading: const Icon(Icons.settings_outlined, color: bordo),
                      title: const Text('Configurações'),
                      selected: abaAtual == 'configuracoes',
                      onTap: () => _abrirAba('configuracoes'),
                    ),
                    ListTile(
                      leading: const Icon(Icons.logout, color: bordo),
                      title: const Text('Sair da conta'),
                      onTap: () { Navigator.pop(context); sair(); },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      body: carregandoPreferencias
          ? const Center(child: CircularProgressIndicator(color: bordo))
          : _pagina(abaAtual),
      bottomNavigationBar: carregandoPreferencias ? null : NavigationBar(
        backgroundColor: fundo,
        indicatorColor: const Color(0xFFD8B7A6),
        labelBehavior: NavigationDestinationLabelBehavior.onlyShowSelected,
        selectedIndex: atalhos.contains(abaAtual) ? atalhos.indexOf(abaAtual) : 0,
        onDestinationSelected: (i) => setState(() => abaAtual = atalhos[i]),
        destinations: [
          for (final id in atalhos)
            NavigationDestination(icon: _iconeComContador(id), label: nomesAbas[id]!),
        ],
      ),
    );
  }
}

class AdminDashboardPage extends StatelessWidget {
  const AdminDashboardPage({super.key});
  static const bordo = Color(0xFF49000E);

  @override
  Widget build(BuildContext context) {
    final hoje = DateTime.now();
    final inicio = DateTime(hoje.year, hoje.month, hoje.day);
    final fim = inicio.add(const Duration(days: 1));
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('agendamentos').snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) return const Center(child: Text('Não foi possível carregar o resumo.'));
        if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator(color: bordo));
        final todos = snapshot.data?.docs ?? [];
        final doDia = todos.where((doc) {
          final dados = doc.data();
          final ts = dados['dataHora'];
          return ts is Timestamp && !ts.toDate().isBefore(inicio) && ts.toDate().isBefore(fim) && dados['status'] != 'cancelado';
        }).toList()..sort((a,b) => (a.data()['dataHora'] as Timestamp).compareTo(b.data()['dataHora'] as Timestamp));
        return ListView(padding: const EdgeInsets.all(16), children: [
          const Text('Bem-vinda!', style: TextStyle(color: bordo, fontSize: 24, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          const Text('Resumo do seu estúdio para hoje.'),
          const SizedBox(height: 16),
          Card(color: const Color(0xFFF2E3DA), child: Padding(padding: const EdgeInsets.all(18), child: Row(children: [
            const Icon(Icons.calendar_today, color: bordo, size: 30), const SizedBox(width: 14),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${doDia.length}', style: const TextStyle(color: bordo, fontSize: 28, fontWeight: FontWeight.bold)),
              const Text('procedimentos hoje', style: TextStyle(color: bordo)),
            ])),
          ]))),
          const SizedBox(height: 12),
          StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: FirebaseFirestore.instance.collection('solicitacoes_remarcacao').where('status', isEqualTo: 'aguardando_admin').snapshots(),
            builder: (context, rs) {
              final pendentes = rs.data?.docs.length ?? 0;
              return Card(color: Colors.white, child: ListTile(
                leading: const Icon(Icons.event_repeat, color: bordo),
                title: const Text('Remarcações pendentes'),
                trailing: Badge(isLabelVisible: pendentes > 0, label: Text('$pendentes')),
                subtitle: Text(pendentes == 0 ? 'Nenhuma solicitação aguardando.' : '$pendentes solicitação(ões) aguardando sua análise.'),
              ));
            },
          ),
          const SizedBox(height: 12),
          const Text('Próximos procedimentos', style: TextStyle(color: bordo, fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          if (doDia.isEmpty) const Card(child: Padding(padding: EdgeInsets.all(16), child: Text('Nenhum procedimento agendado para hoje.'))),
          for (final doc in doDia.take(8)) _AdminDashboardBooking(doc: doc),
        ]);
      },
    );
  }
}

class _AdminDashboardBooking extends StatelessWidget {
  const _AdminDashboardBooking({required this.doc});
  static const bordo = Color(0xFF49000E);
  final QueryDocumentSnapshot<Map<String, dynamic>> doc;
  @override
  Widget build(BuildContext context) {
    final dados = doc.data();
    final ts = dados['dataHora'] as Timestamp;
    final uid = dados['uid'] as String? ?? '';
    return Card(color: Colors.white, child: FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      future: uid.isEmpty ? null : FirebaseFirestore.instance.collection('clientes').doc(uid).get(),
      builder: (context, snap) {
        final nome = snap.data?.data()?['nome'] as String? ?? 'Cliente';
        return ListTile(
          leading: CircleAvatar(backgroundColor: const Color(0xFFF2E3DA), child: Text('${two(ts.toDate().hour)}:${two(ts.toDate().minute)}', style: const TextStyle(color: bordo, fontSize: 11, fontWeight: FontWeight.bold))),
          title: Text(dados['servico'] as String? ?? 'Procedimento', style: const TextStyle(fontWeight: FontWeight.bold, color: bordo)),
          subtitle: Text(nome),
          trailing: const Icon(Icons.chevron_right, color: bordo),
        );
      },
    ));
  }
}

class AdminSettingsPage extends StatefulWidget {
  const AdminSettingsPage({super.key, required this.selecionados, required this.salvando, required this.onSalvar});
  final List<String> selecionados;
  final bool salvando;
  final Future<void> Function(List<String>) onSalvar;
  @override
  State<AdminSettingsPage> createState() => _AdminSettingsPageState();
}

class _AdminSettingsPageState extends State<AdminSettingsPage> {
  static const bordo = Color(0xFF49000E);
  static const Map<String, String> nomes = {
    'inicio': 'Início', 'agenda': 'Agenda', 'calendario': 'Calendário', 'bloqueios': 'Bloqueios',
    'remarcar': 'Remarcações', 'clientes': 'Clientes', 'servicos': 'Serviços', 'financeiro': 'Financeiro',
  };
  static const Map<String, IconData> icones = {
    'inicio': Icons.home_outlined, 'agenda': Icons.calendar_month_outlined, 'calendario': Icons.calendar_view_week_outlined,
    'bloqueios': Icons.block_outlined, 'remarcar': Icons.event_repeat_outlined,
    'clientes': Icons.people_outline, 'servicos': Icons.design_services_outlined,
    'financeiro': Icons.account_balance_wallet_outlined,
  };
  late List<String> selecionados;
  @override
  void initState() { super.initState(); selecionados = List<String>.from(widget.selecionados); }

  void _alternar(String id, bool marcado) {
    setState(() {
      if (marcado && !selecionados.contains(id)) {
        if (selecionados.length >= 5) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Você pode escolher no máximo 5 atalhos.')));
          return;
        }
        selecionados.add(id);
      } else if (!marcado) {
        if (selecionados.length <= 1) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Mantenha pelo menos um atalho na barra inferior.')));
          return;
        }
        selecionados.remove(id);
      }
    });
  }

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(16), children: [
    const Text('Configurações', style: TextStyle(color: bordo, fontSize: 22, fontWeight: FontWeight.bold)),
    const SizedBox(height: 6),
    const Text('Escolha de 1 a 5 funcionalidades para deixar na barra inferior. Todas continuam disponíveis no menu de três traços.'),
    const SizedBox(height: 16),
    Text('Atalhos selecionados (${selecionados.length}/5)', style: const TextStyle(color: bordo, fontWeight: FontWeight.bold)),
    const SizedBox(height: 8),
    if (selecionados.isEmpty) const Text('Selecione pelo menos um atalho.'),
    ReorderableListView(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: false,
      onReorderItem: (oldIndex, newIndex) => setState(() {
        final item = selecionados.removeAt(oldIndex);
        selecionados.insert(newIndex, item);
      }),
      children: [
        for (var i = 0; i < selecionados.length; i++)
          Card(
            key: ValueKey(selecionados[i]),
            color: const Color(0xFFF2E3DA),
            child: ListTile(
              leading: ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_handle, color: bordo)),
              title: Text(nomes[selecionados[i]]!, style: const TextStyle(color: bordo)),
              trailing: IconButton(icon: const Icon(Icons.close, color: bordo), onPressed: () => _alternar(selecionados[i], false)),
            ),
          ),
      ],
    ),
    const Divider(height: 28),
    const Text('Adicionar funcionalidades', style: TextStyle(color: bordo, fontWeight: FontWeight.bold)),
    for (final entry in nomes.entries)
      CheckboxListTile(
        value: selecionados.contains(entry.key),
        activeColor: bordo,
        secondary: Icon(icones[entry.key], color: bordo),
        title: Text(entry.value),
        controlAffinity: ListTileControlAffinity.trailing,
        onChanged: (v) => _alternar(entry.key, v ?? false),
      ),
    const SizedBox(height: 12),
    FilledButton.icon(
      onPressed: widget.salvando || selecionados.isEmpty ? null : () => widget.onSalvar(selecionados),
      icon: widget.salvando ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.save_outlined),
      label: Text(widget.salvando ? 'Salvando...' : 'Salvar preferências'),
      style: FilledButton.styleFrom(backgroundColor: bordo, foregroundColor: Colors.white),
    ),
  ]);
}

// ---------- Calendário administrativo: dia, semana e mês ----------
class AdminCalendarPage extends StatefulWidget {
  const AdminCalendarPage({super.key});

  @override
  State<AdminCalendarPage> createState() => _AdminCalendarPageState();
}

class _AdminCalendarPageState extends State<AdminCalendarPage> {
  static const bordo = Color(0xFF49000E);
  static const nude = Color(0xFFD8B7A6);

  String visualizacao = 'Mês';
  DateTime dataSelecionada = DateTime.now();

  String _dataCurta(DateTime data) =>
      '${two(data.day)}/${two(data.month)}/${data.year}';

  String _nomeMes(DateTime data) {
    const meses = [
      'janeiro', 'fevereiro', 'março', 'abril', 'maio', 'junho',
      'julho', 'agosto', 'setembro', 'outubro', 'novembro', 'dezembro',
    ];
    return '${meses[data.month - 1]} de ${data.year}';
  }

  DateTime get _inicioSemana {
    final dia = DateTime(
      dataSelecionada.year,
      dataSelecionada.month,
      dataSelecionada.day,
    );
    return dia.subtract(Duration(days: dia.weekday - 1));
  }

  bool _mesmaData(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  void _navegar(int direcao) {
    setState(() {
      if (visualizacao == 'Mês') {
        dataSelecionada = DateTime(
          dataSelecionada.year,
          dataSelecionada.month + direcao,
          1,
        );
      } else if (visualizacao == 'Semana') {
        dataSelecionada = dataSelecionada.add(Duration(days: 7 * direcao));
      } else {
        dataSelecionada = dataSelecionada.add(Duration(days: direcao));
      }
    });
  }

  Future<void> _escolherData() async {
    final escolhida = await showDatePicker(
      context: context,
      initialDate: dataSelecionada,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
      helpText: 'Escolha uma data',
      cancelText: 'Cancelar',
      confirmText: 'Selecionar',
    );
    if (escolhida != null) {
      setState(() => dataSelecionada = escolhida);
    }
  }

  List<QueryDocumentSnapshot<Map<String, dynamic>>> _agendamentosDoDia(
      List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
      DateTime dia,
      ) {
    final resultado = docs.where((doc) {
      final valor = doc.data()['dataHora'];
      return valor is Timestamp && _mesmaData(valor.toDate(), dia);
    }).toList();
    resultado.sort((a, b) {
      final da = a.data()['dataHora'] as Timestamp;
      final db = b.data()['dataHora'] as Timestamp;
      return da.compareTo(db);
    });
    return resultado;
  }

  Color _corStatus(String status) {
    switch (status) {
      case 'confirmado':
        return Colors.green.shade700;
      case 'aguardando_pagamento':
        return Colors.orange.shade800;
      case 'cancelado':
        return Colors.red.shade700;
      case 'concluido':
      case 'concluído':
        return Colors.blue.shade700;
      default:
        return Colors.blueGrey;
    }
  }

  String _textoStatus(String status) {
    switch (status) {
      case 'confirmado':
        return 'Confirmado';
      case 'aguardando_pagamento':
        return 'Aguardando pagamento';
      case 'cancelado':
        return 'Cancelado';
      case 'concluido':
      case 'concluído':
        return 'Concluído';
      default:
        return status.isEmpty ? 'Status não informado' : status;
    }
  }

  Widget _cabecalhoPeriodo() {
    final texto = visualizacao == 'Mês'
        ? _nomeMes(dataSelecionada)
        : visualizacao == 'Semana'
        ? '${_dataCurta(_inicioSemana)} – ${_dataCurta(_inicioSemana.add(const Duration(days: 6)))}'
        : _dataCurta(dataSelecionada);

    return Row(
      children: [
        IconButton(
          tooltip: 'Período anterior',
          onPressed: () => _navegar(-1),
          icon: const Icon(Icons.chevron_left, color: bordo),
        ),
        Expanded(
          child: InkWell(
            onTap: _escolherData,
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(
                texto,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: bordo,
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: 'Próximo período',
          onPressed: () => _navegar(1),
          icon: const Icon(Icons.chevron_right, color: bordo),
        ),
        IconButton(
          tooltip: 'Ir para hoje',
          onPressed: () => setState(() => dataSelecionada = DateTime.now()),
          icon: const Icon(Icons.today, color: bordo),
        ),
      ],
    );
  }

  Widget _gradeMes(
      List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
      ) {
    final primeiroDia = DateTime(dataSelecionada.year, dataSelecionada.month, 1);
    final quantidadeDias =
        DateTime(dataSelecionada.year, dataSelecionada.month + 1, 0).day;
    final deslocamento = primeiroDia.weekday - 1;
    final quantidadeCelulas = ((deslocamento + quantidadeDias + 6) ~/ 7) * 7;
    const diasSemana = ['Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb', 'Dom'];

    return Column(
      children: [
        Row(
          children: [
            for (final dia in diasSemana)
              Expanded(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      dia,
                      style: const TextStyle(
                        color: Colors.black54,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: quantidadeCelulas,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
            mainAxisSpacing: 4,
            crossAxisSpacing: 4,
            childAspectRatio: 0.9,
          ),
          itemBuilder: (context, index) {
            final numeroDia = index - deslocamento + 1;
            if (numeroDia < 1 || numeroDia > quantidadeDias) {
              return const SizedBox.shrink();
            }

            final dia = DateTime(
              dataSelecionada.year,
              dataSelecionada.month,
              numeroDia,
            );
            final quantidade = _agendamentosDoDia(docs, dia).length;
            final selecionado = _mesmaData(dia, dataSelecionada);
            final hoje = _mesmaData(dia, DateTime.now());

            return InkWell(
              onTap: () => setState(() {
                dataSelecionada = dia;
                visualizacao = 'Dia';
              }),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                decoration: BoxDecoration(
                  color: selecionado ? nude : Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: hoje ? bordo : const Color(0xFFEDE5E1),
                    width: hoje ? 1.5 : 0.7,
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      '$numeroDia',
                      style: TextStyle(
                        color: bordo,
                        fontWeight: selecionado || hoje
                            ? FontWeight.bold
                            : FontWeight.normal,
                      ),
                    ),
                    const SizedBox(height: 3),
                    if (quantidade > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: bordo,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '$quantidade',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      )
                    else
                      const SizedBox(height: 11),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _seletorSemana(
      List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
      ) {
    const nomes = ['Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb', 'Dom'];
    return Row(
      children: [
        for (var i = 0; i < 7; i++)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: InkWell(
                onTap: () => setState(
                      () => dataSelecionada = _inicioSemana.add(Duration(days: i)),
                ),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 2),
                  decoration: BoxDecoration(
                    color: _mesmaData(
                      _inicioSemana.add(Duration(days: i)),
                      dataSelecionada,
                    )
                        ? nude
                        : Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFEDE5E1)),
                  ),
                  child: Column(
                    children: [
                      Text(
                        nomes[i],
                        style: const TextStyle(fontSize: 10, color: Colors.black54),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${_inicioSemana.add(Duration(days: i)).day}',
                        style: const TextStyle(
                          color: bordo,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${_agendamentosDoDia(docs, _inicioSemana.add(Duration(days: i))).length}',
                        style: const TextStyle(fontSize: 9, color: bordo),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _cartaoAgendamento(
      QueryDocumentSnapshot<Map<String, dynamic>> doc,
      ) {
    final dados = doc.data();
    final timestamp = dados['dataHora'];
    final data = timestamp is Timestamp ? timestamp.toDate() : null;
    final uid = dados['uid'] as String? ?? '';
    final status = dados['status'] as String? ?? '';
    final cor = _corStatus(status);

    return FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      future: uid.isEmpty
          ? null
          : FirebaseFirestore.instance.collection('clientes').doc(uid).get(),
      builder: (context, clienteSnapshot) {
        final cliente = clienteSnapshot.data?.data();
        final nome = cliente?['nome'] as String? ??
            (uid.isEmpty ? 'Cliente não identificado' : 'Cliente');
        final telefone = cliente?['telefone'] as String? ?? '';
        final hora = data == null ? '--:--' : '${two(data.hour)}:${two(data.minute)}';
        final valor = dados['valorTotal'];

        return Card(
          elevation: 0,
          color: Colors.white,
          margin: const EdgeInsets.only(bottom: 9),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: Color(0xFFEDE5E1)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 58,
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF2E3DA),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    hora,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: bordo,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        dados['servico'] as String? ?? 'Procedimento',
                        style: const TextStyle(
                          color: bordo,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(nome, style: const TextStyle(fontSize: 13)),
                      if (telefone.isNotEmpty)
                        Text(
                          formatarTelefone(telefone),
                          style: const TextStyle(
                            color: Colors.black54,
                            fontSize: 12,
                          ),
                        ),
                      if (data != null)
                        Text(
                          _dataCurta(data),
                          style: const TextStyle(
                            color: Colors.black54,
                            fontSize: 12,
                          ),
                        ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: cor.withValues(alpha: 0.10),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              _textoStatus(status),
                              style: TextStyle(
                                color: cor,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (dados['duracaoMinutos'] is num)
                            Text(
                              '${(dados['duracaoMinutos'] as num).toInt()} min',
                              style: const TextStyle(
                                color: Colors.black54,
                                fontSize: 11,
                              ),
                            ),
                          if (valor is num)
                            Text(
                              brl(valor.toDouble()),
                              style: const TextStyle(
                                color: bordo,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _listaDoDia(
      List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
      DateTime dia,
      ) {
    final doDia = _agendamentosDoDia(docs, dia);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 12, 2, 9),
          child: Text(
            '${_dataCurta(dia)} • ${doDia.where((d) => d.data()['status'] != 'cancelado').length} procedimento(s)',
            style: const TextStyle(
              color: bordo,
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        if (doDia.isEmpty)
          const Card(
            color: Colors.white,
            child: Padding(
              padding: EdgeInsets.all(18),
              child: Center(
                child: Text(
                  'Nenhum procedimento neste dia.',
                  style: TextStyle(color: Colors.black54),
                ),
              ),
            ),
          )
        else
          for (final doc in doDia) _cartaoAgendamento(doc),
      ],
    );
  }

  Widget _conteudoCalendario(
      List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
      ) {
    if (visualizacao == 'Mês') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _gradeMes(docs),
          const SizedBox(height: 10),
          _listaDoDia(docs, dataSelecionada),
        ],
      );
    }

    if (visualizacao == 'Semana') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _seletorSemana(docs),
          const SizedBox(height: 10),
          for (var i = 0; i < 7; i++)
            _listaDoDia(docs, _inicioSemana.add(Duration(days: i))),
        ],
      );
    }

    return _listaDoDia(docs, dataSelecionada);
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('agendamentos').snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Center(
            child: Text('Não foi possível carregar o calendário.'),
          );
        }
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(
            child: CircularProgressIndicator(color: bordo),
          );
        }

        final docs = snapshot.data?.docs.toList() ?? [];
        docs.removeWhere((doc) => doc.data()['dataHora'] is! Timestamp);
        docs.sort((a, b) {
          final da = a.data()['dataHora'] as Timestamp;
          final db = b.data()['dataHora'] as Timestamp;
          return da.compareTo(db);
        });

        return ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
          children: [
            const Text(
              'Calendário de procedimentos',
              style: TextStyle(
                color: bordo,
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 10),
            Card(
              color: const Color(0xFFF2E3DA),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  children: [
                    const Icon(Icons.event_available, color: bordo, size: 26),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('PROCEDIMENTOS EM ${_dataCurta(dataSelecionada)}',
                              style: const TextStyle(color: bordo, fontSize: 11, fontWeight: FontWeight.w600)),
                          Text(
                            '${_agendamentosDoDia(docs, dataSelecionada).where((d) => d.data()['status'] != 'cancelado').length} procedimentos agendados',
                            style: const TextStyle(color: bordo, fontSize: 19, fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'Dia', label: Text('Dia'), icon: Icon(Icons.today)),
                ButtonSegment(value: 'Semana', label: Text('Semana'), icon: Icon(Icons.view_week)),
                ButtonSegment(value: 'Mês', label: Text('Mês'), icon: Icon(Icons.calendar_month)),
              ],
              selected: {visualizacao},
              onSelectionChanged: (selecionados) {
                setState(() => visualizacao = selecionados.first);
              },
              style: SegmentedButton.styleFrom(
                selectedBackgroundColor: nude,
                selectedForegroundColor: bordo,
              ),
            ),
            const SizedBox(height: 8),
            _cabecalhoPeriodo(),
            const SizedBox(height: 4),
            _conteudoCalendario(docs),
          ],
        );
      },
    );
  }
}

// ---------- Bloqueios de datas e horários (administrativo) ----------
class AdminBlocksPage extends StatelessWidget {
  const AdminBlocksPage({super.key});

  static const bordo = Color(0xFF49000E);

  Future<void> _novoBloqueio(BuildContext context) async {
    final resultado = await showDialog<_DadosBloqueio>(
      context: context,
      builder: (_) => const _BloqueioDialog(),
    );
    if (resultado == null) return;

    final banco = FirebaseFirestore.instance;
    final data = chaveData(resultado.data);
    final id = resultado.tipo == 'dia'
        ? 'dia_$data'
        : 'hora_${data}_${resultado.hora!.substring(0, 2)}';
    final referencia = banco.collection('bloqueios').doc(id);

    try {
      await banco.runTransaction((transacao) async {
        final referenciasVerificacao = resultado.tipo == 'dia'
            ? [
          for (final h in [9, 10, 11, 13, 14, 15, 16, 17])
            banco.collection('horarios').doc('${data}_${two(h)}'),
        ]
            : [
          banco.collection('horarios').doc(
            '${data}_${resultado.hora!.substring(0, 2)}',
          ),
        ];
        final reservas = <DocumentSnapshot<Map<String, dynamic>>>[];
        final reservasTemporarias = <DocumentSnapshot<Map<String, dynamic>>>[];
        for (final ref in referenciasVerificacao) {
          reservas.add(await transacao.get(ref));
          reservasTemporarias.add(await transacao.get(
            banco.collection('reservas_remarcacao').doc(ref.id),
          ));
        }
        if (reservas.any((reserva) => reserva.exists) ||
            reservasTemporarias.any((reserva) => reserva.exists)) {
          throw StateError(resultado.tipo == 'dia'
              ? 'Não é possível bloquear o dia: já existe horário reservado ou uma remarcação pendente.'
              : 'Este horário já está reservado ou há uma remarcação pendente.');
        }
        transacao.set(referencia, {
          'data': data,
          'tipo': resultado.tipo,
          if (resultado.tipo == 'hora') 'hora': resultado.hora,
          'criadoEm': FieldValue.serverTimestamp(),
        });
      });
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Bloqueio cadastrado com sucesso.'),
        ));
      }
    } on StateError catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } on FirebaseException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(e.code == 'permission-denied'
              ? 'Sem permissão para cadastrar bloqueios. Confira as regras do Firestore.'
              : 'Não foi possível cadastrar o bloqueio.'),
        ));
      }
    }
  }

  Future<void> _excluir(BuildContext context, String id) async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remover bloqueio?'),
        content: const Text('A data ou horário ficará disponível novamente para agendamento.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Remover')),
        ],
      ),
    );
    if (confirmar == true) {
      await FirebaseFirestore.instance.collection('bloqueios').doc(id).delete();
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('bloqueios').snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Center(child: Text('Não foi possível carregar os bloqueios.'));
        }
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator(color: bordo));
        }
        final docs = snapshot.data?.docs.toList() ?? [];
        docs.sort((a, b) {
          final da = a.data()['data'] as String? ?? '';
          final db = b.data()['data'] as String? ?? '';
          final cmp = da.compareTo(db);
          if (cmp != 0) return cmp;
          return (a.data()['hora'] as String? ?? '').compareTo(b.data()['hora'] as String? ?? '');
        });
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text('Gerenciar disponibilidade', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: bordo)),
            const SizedBox(height: 6),
            const Text('Bloqueie um dia inteiro ou um horário específico para impedir novos agendamentos.'),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: () => _novoBloqueio(context),
              icon: const Icon(Icons.add),
              label: const Text('Bloquear data ou horário'),
              style: FilledButton.styleFrom(backgroundColor: bordo),
            ),
            const SizedBox(height: 16),
            if (docs.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text('Nenhum bloqueio cadastrado.', textAlign: TextAlign.center),
              ),
            for (final doc in docs)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.event_busy, color: bordo),
                  title: Text(doc.data()['tipo'] == 'dia'
                      ? 'Dia inteiro • ${doc.data()['data'] ?? ''}'
                      : '${doc.data()['data'] ?? ''} • ${doc.data()['hora'] ?? ''}'),
                  subtitle: Text(doc.data()['tipo'] == 'dia' ? 'Sem atendimento nesta data' : 'Horário indisponível'),
                  trailing: IconButton(
                    tooltip: 'Remover bloqueio',
                    icon: const Icon(Icons.delete_outline, color: bordo),
                    onPressed: () => _excluir(context, doc.id),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _DadosBloqueio {
  final DateTime data;
  final String tipo;
  final String? hora;
  const _DadosBloqueio(this.data, this.tipo, this.hora);
}

class _BloqueioDialog extends StatefulWidget {
  const _BloqueioDialog();
  @override
  State<_BloqueioDialog> createState() => _BloqueioDialogState();
}

class _BloqueioDialogState extends State<_BloqueioDialog> {
  DateTime data = DateTime.now().add(const Duration(days: 1));
  String tipo = 'dia';
  String hora = '09:00';
  static const horarios = ['09:00', '10:00', '11:00', '13:00', '14:00', '15:00', '16:00', '17:00'];

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Novo bloqueio'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          OutlinedButton.icon(
            onPressed: () async {
              final escolhida = await showDatePicker(
                context: context,
                initialDate: data,
                firstDate: DateTime.now(),
                lastDate: DateTime.now().add(const Duration(days: 365)),
                selectableDayPredicate: (d) => d.weekday != DateTime.sunday,
              );
              if (escolhida != null) setState(() => data = escolhida);
            },
            icon: const Icon(Icons.calendar_month),
            label: Text('${two(data.day)}/${two(data.month)}/${data.year}'),
          ),
          const SizedBox(height: 12),
          RadioGroup<String>(
            groupValue: tipo,
            onChanged: (value) {
              if (value != null) {
                setState(() => tipo = value);
              }
            },
            child: Column(
              children: [
                RadioListTile<String>(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Bloquear o dia inteiro'),
                  value: 'dia',
                ),
                RadioListTile<String>(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Bloquear um horário'),
                  value: 'hora',
                ),
              ],
            ),
          ),
          if (tipo == 'hora')
            DropdownButtonFormField<String>(
              initialValue: hora,
              decoration: const InputDecoration(labelText: 'Horário'),
              items: [for (final h in horarios) DropdownMenuItem(value: h, child: Text(h))],
              onChanged: (v) => setState(() => hora = v ?? hora),
            ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          onPressed: () => Navigator.pop(context, _DadosBloqueio(data, tipo, tipo == 'hora' ? hora : null)),
          child: const Text('Salvar bloqueio'),
        ),
      ],
    );
  }
}

class AdminBookingsPage extends StatelessWidget {
  const AdminBookingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('agendamentos').snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Center(
            child: Text('Não foi possível carregar os agendamentos.'),
          );
        }
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(
            child: CircularProgressIndicator(color: Color(0xFF49000E)),
          );
        }

        final docs = snapshot.data?.docs.toList() ?? [];
        docs.sort((a, b) {
          final aData = a.data()['dataHora'];
          final bData = b.data()['dataHora'];
          if (aData is! Timestamp || bData is! Timestamp) return 0;
          return aData.compareTo(bData);
        });

        if (docs.isEmpty) {
          return const Center(child: Text('Ainda não há agendamentos.'));
        }

// Agrupa pelo UID do Firebase. Agendamentos sem UID ficam separados.
        final Map<String, List<QueryDocumentSnapshot<Map<String, dynamic>>>>
        grupos = {};
        for (final doc in docs) {
          final uid = doc.data()['uid'] as String? ?? '';
          final chave = uid.isEmpty ? 'sem_uid_${doc.id}' : uid;
          grupos.putIfAbsent(chave, () => []).add(doc);
        }

        final gruposOrdenados = grupos.entries.toList()
          ..sort((a, b) {
            final aData = a.value.first.data()['dataHora'];
            final bData = b.value.first.data()['dataHora'];
            if (aData is! Timestamp || bData is! Timestamp) return 0;
            return aData.compareTo(bData);
          });

        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              'Clientes com agendamentos (${grupos.length})',
              style: const TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.bold,
                color: Color(0xFF49000E),
              ),
            ),
            const SizedBox(height: 12),
            for (final grupo in gruposOrdenados)
              _AdminClientBookingsGroup(
                uid: grupo.key.startsWith('sem_uid_') ? '' : grupo.key,
                agendamentos: grupo.value,
              ),
          ],
        );
      },
    );
  }
}

class _AdminClientBookingsGroup extends StatelessWidget {
  const _AdminClientBookingsGroup({
    required this.uid,
    required this.agendamentos,
  });

  final String uid;
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> agendamentos;

  @override
  Widget build(BuildContext context) {
    final quantidade = agendamentos.length;

    return FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      future: uid.isEmpty
          ? null
          : FirebaseFirestore.instance.collection('clientes').doc(uid).get(),
      builder: (context, clienteSnapshot) {
        final cliente = clienteSnapshot.data?.data();
        final nome = uid.isEmpty
            ? 'Cliente não identificado'
            : (cliente?['nome'] as String? ??
            (clienteSnapshot.connectionState == ConnectionState.waiting
                ? 'Carregando cliente...'
                : 'Nome não encontrado'));
        final telefone = cliente?['telefone'] as String? ?? '';

        return Card(
          color: Colors.white,
          margin: const EdgeInsets.only(bottom: 10),
          child: ExpansionTile(
            leading: const CircleAvatar(
              backgroundColor: Color(0xFFF2E3DA),
              child: Icon(Icons.person_outline, color: Color(0xFF49000E)),
            ),
            title: Row(
              children: [
                Expanded(
                  child: Text(
                    nome,
                    style: const TextStyle(
                      color: Color(0xFF49000E),
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                if (quantidade > 1)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF2E3DA),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      '$quantidade procedimentos',
                      style: const TextStyle(
                        color: Color(0xFF49000E),
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
            subtitle: Text(
              telefone.isNotEmpty
                  ? telefone
                  : (uid.isEmpty ? 'Sem cadastro vinculado' : 'Telefone não informado'),
            ),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            children: [
              const Divider(height: 1),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  quantidade > 1
                      ? 'Procedimentos agendados'
                      : 'Detalhes do agendamento',
                  style: const TextStyle(
                    color: Color(0xFF49000E),
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              for (var i = 0; i < agendamentos.length; i++) ...[
                _AdminBookingDetail(agendamento: agendamentos[i]),
                if (i < agendamentos.length - 1)
                  const Divider(height: 14),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _AdminBookingDetail extends StatelessWidget {
  const _AdminBookingDetail({required this.agendamento});

  final QueryDocumentSnapshot<Map<String, dynamic>> agendamento;

  @override
  Widget build(BuildContext context) {
    final dados = agendamento.data();
    final data = dados['dataHora'];
    final quando = data is Timestamp
        ? fmt(data.toDate())
        : 'Data não informada';
    final valor = dados['valorTotal'];
    final status = dados['status'] as String? ?? 'Não informado';
    final duracao = dados['duracaoMinutos'];

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.event_available,
            color: Color(0xFF49000E),
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  dados['servico'] as String? ?? 'Serviço',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 3),
                Text(
                  quando,
                  style: const TextStyle(color: Colors.black54, fontSize: 12),
                ),
                if (duracao is num)
                  Text(
                    '${duracao.toInt()} minutos',
                    style: const TextStyle(color: Colors.black54, fontSize: 12),
                  ),
                const SizedBox(height: 3),
                Text(
                  'Status: $status',
                  style: const TextStyle(color: Colors.black54, fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            valor is num ? brl(valor.toDouble()) : '--',
            style: const TextStyle(
              color: Color(0xFF49000E),
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}

class AdminClientsPage extends StatefulWidget {
  const AdminClientsPage({super.key});

  @override
  State<AdminClientsPage> createState() => _AdminClientsPageState();
}

class _AdminClientsPageState extends State<AdminClientsPage> {
  static const bordo = Color(0xFF49000E);
  final TextEditingController pesquisaController = TextEditingController();
  String pesquisa = '';

  @override
  void dispose() {
    pesquisaController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('clientes').snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Center(
            child: Text('Não foi possível carregar os clientes.'),
          );
        }

        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(
            child: CircularProgressIndicator(color: bordo),
          );
        }

        final docs = snapshot.data?.docs.toList() ?? [];

        docs.sort((a, b) {
          final nomeA = (a.data()['nome'] as String? ?? '').toLowerCase();
          final nomeB = (b.data()['nome'] as String? ?? '').toLowerCase();
          return nomeA.compareTo(nomeB);
        });

        final termo = pesquisa.trim().toLowerCase();
        final clientesFiltrados = docs.where((doc) {
          final dados = doc.data();
          final nome = (dados['nome'] as String? ?? '').toLowerCase();
          final email = (dados['email'] as String? ?? '').toLowerCase();
          return nome.contains(termo) || email.contains(termo);
        }).toList();

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: TextField(
                controller: pesquisaController,
                onChanged: (valor) => setState(() => pesquisa = valor),
                decoration: InputDecoration(
                  hintText: 'Pesquisar por nome ou e-mail',
                  prefixIcon: const Icon(Icons.search, color: bordo),
                  suffixIcon: pesquisa.isEmpty
                      ? null
                      : IconButton(
                    tooltip: 'Limpar pesquisa',
                    onPressed: () {
                      pesquisaController.clear();
                      setState(() => pesquisa = '');
                    },
                    icon: const Icon(Icons.close),
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: bordo),
                  ),
                  filled: true,
                  fillColor: Colors.white,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  termo.isEmpty
                      ? 'Clientes cadastrados (${docs.length})'
                      : 'Resultados (${clientesFiltrados.length}) de ${docs.length} clientes',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: bordo,
                  ),
                ),
              ),
            ),
            Expanded(
              child: clientesFiltrados.isEmpty
                  ? Center(
                child: Text(
                  docs.isEmpty
                      ? 'Ainda não há clientes cadastrados.'
                      : 'Nenhum cliente encontrado.',
                  textAlign: TextAlign.center,
                ),
              )
                  : ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                itemCount: clientesFiltrados.length,
                itemBuilder: (context, index) {
                  final dados = clientesFiltrados[index].data();
                  final nome =
                      dados['nome'] as String? ?? 'Nome não informado';
                  final email = dados['email'] as String? ?? '';
                  final telefone = dados['telefone'] as String? ?? '';
                  final cpf = dados['cpf'] as String? ?? '';

                  return Card(
                    color: Colors.white,
                    margin: const EdgeInsets.only(bottom: 10),
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      leading: const CircleAvatar(
                        backgroundColor: Color(0xFFF2E3DA),
                        child: Icon(
                          Icons.person_outline,
                          color: bordo,
                        ),
                      ),
                      title: Text(
                        nome,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (email.isNotEmpty)
                              Text('E-mail: $email'),
                            if (telefone.isNotEmpty)
                              Text('Telefone: $telefone'),
                            if (cpf.isNotEmpty) Text('CPF: $cpf'),
                          ],
                        ),
                      ),
                      isThreeLine: email.isNotEmpty &&
                          telefone.isNotEmpty &&
                          cpf.isNotEmpty,
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => AdminClientHistoryPage(
                              clienteId: clientesFiltrados[index].id,
                              dadosCliente: dados,
                            ),
                          ),
                        );
                      },
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

// ---------- Ficha e histórico individual da cliente ----------
class AdminClientHistoryPage extends StatefulWidget {
  const AdminClientHistoryPage({
    super.key,
    required this.clienteId,
    required this.dadosCliente,
  });

  final String clienteId;
  final Map<String, dynamic> dadosCliente;

  @override
  State<AdminClientHistoryPage> createState() => _AdminClientHistoryPageState();
}

class _AdminClientHistoryPageState extends State<AdminClientHistoryPage> {
  static const bordo = Color(0xFF49000E);
  final TextEditingController observacoesController = TextEditingController();
  bool carregouObservacoes = false;
  bool salvandoObservacoes = false;

  @override
  void dispose() {
    observacoesController.dispose();
    super.dispose();
  }

  Future<void> salvarObservacoes() async {
    final usuario = FirebaseAuth.instance.currentUser;
    if (usuario == null) return;
    setState(() => salvandoObservacoes = true);
    try {
      await FirebaseFirestore.instance
          .collection('observacoes_clientes')
          .doc(widget.clienteId)
          .set({
        'uidCliente': widget.clienteId,
        'observacoes': observacoesController.text.trim(),
        'atualizadoEm': FieldValue.serverTimestamp(),
        'atualizadoPor': usuario.uid,
      }, SetOptions(merge: true));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Observações salvas com sucesso.')),
        );
      }
    } on FirebaseException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.code == 'permission-denied'
              ? 'As regras do Firestore precisam permitir as observações administrativas.'
              : 'Não foi possível salvar as observações.')),
        );
      }
    } finally {
      if (mounted) setState(() => salvandoObservacoes = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final nome = widget.dadosCliente['nome'] as String? ?? 'Cliente';
    final email = widget.dadosCliente['email'] as String? ?? '';
    final telefone = widget.dadosCliente['telefone'] as String? ?? '';
    final cpf = widget.dadosCliente['cpf'] as String? ?? '';

    return Scaffold(
      backgroundColor: const Color(0xFFFAF5F1),
      appBar: AppBar(
        backgroundColor: const Color(0xFFFAF5F1),
        foregroundColor: bordo,
        title: const Text('Histórico da cliente'),
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance
            .collection('agendamentos')
            .where('uid', isEqualTo: widget.clienteId)
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(child: Text('Não foi possível carregar o histórico.'));
          }
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator(color: bordo));
          }

          final agendamentos = snapshot.data?.docs.toList() ?? [];
          agendamentos.sort((a, b) {
            final da = a.data()['dataHora'];
            final db = b.data()['dataHora'];
            if (da is Timestamp && db is Timestamp) return db.compareTo(da);
            return 0;
          });

          final agora = DateTime.now();
          int concluidos = 0;
          int cancelados = 0;
          int futuros = 0;
          for (final doc in agendamentos) {
            final dados = doc.data();
            final status = dados['status'] as String? ?? '';
            final dh = dados['dataHora'];
            if (status == 'cancelado') {
              cancelados++;
            } else if (dh is Timestamp && dh.toDate().isBefore(agora) && status == 'confirmado') {
              concluidos++;
            } else if (dh is Timestamp && !dh.toDate().isBefore(agora)) {
              futuros++;
            }
          }

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                color: Colors.white,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        const CircleAvatar(
                          radius: 27,
                          backgroundColor: Color(0xFFF2E3DA),
                          child: Icon(Icons.person, color: bordo, size: 30),
                        ),
                        const SizedBox(width: 12),
                        Expanded(child: Text(nome, style: const TextStyle(
                          fontSize: 20, fontWeight: FontWeight.bold, color: bordo,
                        ))),
                      ]),
                      const Divider(height: 24),
                      if (telefone.isNotEmpty) Text('Telefone: ${formatarTelefone(telefone)}'),
                      if (email.isNotEmpty) Text('E-mail: $email'),
                      if (cpf.isNotEmpty) Text('CPF: $cpf'),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                color: Colors.white,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Resumo de atendimentos', style: TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 17, color: bordo,
                    )),
                    const SizedBox(height: 14),
                    Row(children: [
                      _ResumoHistorico(valor: concluidos, legenda: 'Concluídos'),
                      _ResumoHistorico(valor: cancelados, legenda: 'Cancelados'),
                      _ResumoHistorico(valor: futuros, legenda: 'Futuros'),
                    ]),
                  ]),
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(4, 18, 4, 8),
                child: Text('Histórico de procedimentos', style: TextStyle(
                  fontSize: 18, fontWeight: FontWeight.bold, color: bordo,
                )),
              ),
              if (agendamentos.isEmpty)
                const Card(color: Colors.white, child: Padding(
                  padding: EdgeInsets.all(18),
                  child: Text('Esta cliente ainda não possui agendamentos.'),
                )),
              for (final doc in agendamentos)
                _CartaoHistoricoAgendamento(dados: doc.data()),
              const Padding(
                padding: EdgeInsets.fromLTRB(4, 18, 4, 8),
                child: Text('Remarcações', style: TextStyle(
                  fontSize: 18, fontWeight: FontWeight.bold, color: bordo,
                )),
              ),
              StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: FirebaseFirestore.instance
                    .collection('solicitacoes_remarcacao')
                    .where('uid', isEqualTo: widget.clienteId)
                    .snapshots(),
                builder: (context, remarcacoes) {
                  if (remarcacoes.hasError) {
                    return const Text('Não foi possível carregar as remarcações.');
                  }
                  final itens = remarcacoes.data?.docs ?? [];
                  if (itens.isEmpty) {
                    return const Card(color: Colors.white, child: Padding(
                      padding: EdgeInsets.all(16), child: Text('Nenhuma solicitação de remarcação.'),
                    ));
                  }
                  return Column(children: [
                    for (final item in itens)
                      Card(color: Colors.white, child: ListTile(
                        leading: const Icon(Icons.event_repeat, color: bordo),
                        title: Text(item.data()['servico'] as String? ?? 'Procedimento'),
                        subtitle: Text('Solicitação: ${item.data()['status'] ?? '—'}'),
                        trailing: item.data()['dataHoraSolicitada'] is Timestamp
                            ? Text(fmt((item.data()['dataHoraSolicitada'] as Timestamp).toDate()),
                            textAlign: TextAlign.end, style: const TextStyle(fontSize: 11))
                            : null,
                      )),
                  ]);
                },
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(4, 18, 4, 8),
                child: Text('Observações internas', style: TextStyle(
                  fontSize: 18, fontWeight: FontWeight.bold, color: bordo,
                )),
              ),
              StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                stream: FirebaseFirestore.instance
                    .collection('observacoes_clientes')
                    .doc(widget.clienteId)
                    .snapshots(),
                builder: (context, obs) {
                  if (!carregouObservacoes && obs.hasData) {
                    observacoesController.text = obs.data?.data()?['observacoes'] as String? ?? '';
                    carregouObservacoes = true;
                  }
                  return Card(
                    color: Colors.white,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(children: [
                        TextField(
                          controller: observacoesController,
                          minLines: 3,
                          maxLines: 6,
                          decoration: const InputDecoration(
                            hintText: 'Anotações visíveis somente para a administração...',
                            border: OutlineInputBorder(),
                            alignLabelWithHint: true,
                          ),
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: salvandoObservacoes ? null : salvarObservacoes,
                            icon: salvandoObservacoes
                                ? const SizedBox(width: 18, height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2))
                                : const Icon(Icons.save_outlined),
                            label: const Text('Salvar observações'),
                            style: FilledButton.styleFrom(backgroundColor: bordo),
                          ),
                        ),
                      ]),
                    ),
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ResumoHistorico extends StatelessWidget {
  const _ResumoHistorico({required this.valor, required this.legenda});
  final int valor;
  final String legenda;
  @override
  Widget build(BuildContext context) => Expanded(child: Column(children: [
    Text('$valor', style: const TextStyle(fontSize: 25, fontWeight: FontWeight.bold, color: Color(0xFF49000E))),
    Text(legenda, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11)),
  ]));
}

class _CartaoHistoricoAgendamento extends StatelessWidget {
  const _CartaoHistoricoAgendamento({required this.dados});
  final Map<String, dynamic> dados;
  @override
  Widget build(BuildContext context) {
    final status = dados['status'] as String? ?? '';
    final data = dados['dataHora'];
    final dataPassada = data is Timestamp && data.toDate().isBefore(DateTime.now());
    final cancelado = status == 'cancelado';
    final concluido = status == 'confirmado' && dataPassada;
    final legenda = cancelado ? 'Cancelado' : concluido ? 'Concluído' : status == 'aguardando_pagamento' ? 'Aguardando pagamento' : 'Agendado';
    final cor = cancelado ? Colors.red : concluido ? Colors.green : Colors.orange;
    final valor = (dados['valorTotal'] as num?)?.toDouble();
    return Card(
      color: Colors.white,
      child: ListTile(
        leading: Icon(cancelado ? Icons.event_busy : concluido ? Icons.check_circle : Icons.event, color: cor),
        title: Text(dados['servico'] as String? ?? 'Procedimento', style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF49000E))),
        subtitle: Text(data is Timestamp ? fmt(data.toDate()) : 'Data não informada'),
        trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(legenda, style: TextStyle(color: cor, fontSize: 11, fontWeight: FontWeight.w600)),
          if (valor != null) Text(brl(valor), style: const TextStyle(fontSize: 11)),
        ]),
      ),
    );
  }
}

// O diálogo mantém seus próprios controllers. Eles só são descartados
// quando a rota do diálogo termina de sair da árvore de widgets.
class _ServicoDialog extends StatefulWidget {
  const _ServicoDialog({required this.dadosIniciais});

  final Map<String, dynamic> dadosIniciais;

  @override
  State<_ServicoDialog> createState() => _ServicoDialogState();
}

class _ServicoDialogState extends State<_ServicoDialog> {
  late final TextEditingController nome;
  late final TextEditingController minutos;
  late final TextEditingController preco;
  final formKey = GlobalKey<FormState>();
  late String categoriaSelecionada;

  @override
  void initState() {
    super.initState();
    final dados = widget.dadosIniciais;
    nome = TextEditingController(text: dados['nome'] as String? ?? '');
    minutos = TextEditingController(
      text: (dados['minutos'] ?? '').toString(),
    );
    preco = TextEditingController(
      text: (dados['preco'] ?? '').toString().replaceAll('.', ','),
    );
    categoriaSelecionada =
    dados['categoria'] == 'Lábios' ? 'Lábios' : 'Sobrancelhas';
  }

  @override
  void dispose() {
    nome.dispose();
    minutos.dispose();
    preco.dispose();
    super.dispose();
  }

  void salvar() {
    if (!formKey.currentState!.validate()) return;

    Navigator.of(context).pop(<String, dynamic>{
      'nome': nome.text.trim(),
      'categoria': categoriaSelecionada,
      'minutos': int.parse(minutos.text.trim()),
      'preco': double.parse(preco.text.trim().replaceAll(',', '.')),
    });
  }

  @override
  Widget build(BuildContext context) {
    final editando = widget.dadosIniciais.isNotEmpty;

    return AlertDialog(
      title: Text(editando ? 'Editar serviço' : 'Novo serviço'),
      content: Form(
        key: formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: nome,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Nome do serviço',
                ),
                validator: (v) =>
                v == null || v.trim().isEmpty ? 'Informe o nome' : null,
              ),
              DropdownButtonFormField<String>(
                initialValue: categoriaSelecionada,
                decoration: const InputDecoration(labelText: 'Categoria'),
                items: const [
                  DropdownMenuItem(
                    value: 'Sobrancelhas',
                    child: Text('Sobrancelhas'),
                  ),
                  DropdownMenuItem(
                    value: 'Lábios',
                    child: Text('Lábios'),
                  ),
                ],
                onChanged: (valor) {
                  if (valor != null) {
                    setState(() => categoriaSelecionada = valor);
                  }
                },
              ),
              TextFormField(
                controller: minutos,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Duração em minutos',
                ),
                validator: (v) {
                  final valor = int.tryParse(v ?? '');
                  return valor == null || valor <= 0
                      ? 'Informe uma duração válida'
                      : null;
                },
              ),
              TextFormField(
                controller: preco,
                keyboardType:
                const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Preço (R\$)'),
                validator: (v) {
                  final valor = double.tryParse(
                    (v ?? '').replaceAll(',', '.'),
                  );
                  return valor == null || valor <= 0
                      ? 'Informe um preço válido'
                      : null;
                },
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: salvar,
          child: const Text('Salvar'),
        ),
      ],
    );
  }
}

// ---------- Gerenciamento de serviços (administrador) ----------
class AdminServicesPage extends StatelessWidget {
  const AdminServicesPage({super.key});
  static const bordo = Color(0xFF49000E);

  Future<void> _importarServicosIniciais(BuildContext context) async {
    final banco = FirebaseFirestore.instance;
    final batch = banco.batch();
    const iniciais = [
      {'id': 'sobrancelhas_fio_a_fio', 'nome': 'Sobrancelhas fio a fio', 'minutos': 120, 'preco': 650.0, 'categoria': 'Sobrancelhas'},
      {'id': 'retoque_ate_60_dias', 'nome': 'Retoque (até 60 dias)', 'minutos': 60, 'preco': 200.0, 'categoria': 'Sobrancelhas'},
      {'id': 'micropigmentacao_labial', 'nome': 'Micropigmentação labial', 'minutos': 150, 'preco': 800.0, 'categoria': 'Lábios'},
    ];
    for (final item in iniciais) {
      final id = item['id'] as String;
      final dados = Map<String, dynamic>.from(item)..remove('id');
      dados['ativo'] = true;
      dados['criadoEm'] = FieldValue.serverTimestamp();
      batch.set(banco.collection('servicos').doc(id), dados, SetOptions(merge: true));
    }
    try {
      await batch.commit();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Serviços iniciais cadastrados!')));
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Não foi possível cadastrar. Confira as regras do Firestore.')));
      }
    }
  }

  Future<void> _editarServico(
      BuildContext context, {
        DocumentSnapshot<Map<String, dynamic>>? documento,
      }) async {
    final dados = documento?.data() ?? {};

    final dadosNovos = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _ServicoDialog(dadosIniciais: dados),
    );

    if (dadosNovos == null || !context.mounted) return;

    dadosNovos['ativo'] = dados['ativo'] as bool? ?? true;
    dadosNovos['atualizadoEm'] = FieldValue.serverTimestamp();

    try {
      if (documento == null) {
        dadosNovos['criadoEm'] = FieldValue.serverTimestamp();
        await FirebaseFirestore.instance
            .collection('servicos')
            .add(dadosNovos);
      } else {
        await documento.reference.update(dadosNovos);
      }

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Serviço salvo com sucesso!')),
        );
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Não foi possível salvar o serviço. Confira as regras do Firestore.',
            ),
          ),
        );
      }
    }
  }

  Future<void> _alterarAtivo(BuildContext context, DocumentSnapshot<Map<String, dynamic>> doc, bool ativo) async {
    try {
      await doc.reference.update({'ativo': ativo, 'atualizadoEm': FieldValue.serverTimestamp()});
    } catch (_) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Não foi possível alterar o status do serviço.')));
    }
  }

  Future<void> _excluirServico(BuildContext context, DocumentSnapshot<Map<String, dynamic>> doc) async {
    final nome = doc.data()?['nome'] as String? ?? 'este serviço';
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Excluir serviço?'),
        content: Text(
          'Tem certeza de que deseja excluir "$nome"? Ele deixará de aparecer para novos agendamentos. Os agendamentos já realizados serão mantidos.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Excluir'),
          ),
        ],
      ),
    );

    if (confirmar != true) return;
    try {
      await doc.reference.delete();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Serviço excluído com sucesso!')),
        );
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Não foi possível excluir o serviço. Confira as regras do Firestore.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('servicos').snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) return const Center(child: Text('Não foi possível carregar os serviços.'));
        if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator(color: bordo));
        final docs = snapshot.data?.docs.toList() ?? [];
        docs.sort((a, b) => (a.data()['nome'] as String? ?? '').compareTo(b.data()['nome'] as String? ?? ''));
        return Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Row(children: [
              const Expanded(child: Text('Gerenciar serviços', style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold, color: bordo))),
              FilledButton.icon(onPressed: () => _editarServico(context), icon: const Icon(Icons.add), label: const Text('Novo')),
            ]),
          ),
          Expanded(child: docs.isEmpty
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Ainda não há serviços no banco de dados.', textAlign: TextAlign.center),
            const SizedBox(height: 12),
            OutlinedButton.icon(onPressed: () => _importarServicosIniciais(context), icon: const Icon(Icons.download), label: const Text('Cadastrar os 3 serviços atuais')),
          ])))
              : ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            itemCount: docs.length,
            itemBuilder: (context, index) {
              final doc = docs[index];
              final dados = doc.data();
              final ativo = dados['ativo'] as bool? ?? false;
              final preco = dados['preco'];
              final minutos = dados['minutos'];
              return Card(
                color: Colors.white,
                child: ListTile(
                  title: Text(dados['nome'] as String? ?? 'Serviço', style: TextStyle(fontWeight: FontWeight.w600, color: ativo ? Colors.black : Colors.grey)),
                  subtitle: Text('${dados['categoria'] ?? 'Sem categoria'} • ${minutos ?? '--'} min • ${preco is num ? brl(preco.toDouble()) : '--'}\n${ativo ? 'Ativo' : 'Desativado'}'),
                  isThreeLine: true,
                  trailing: PopupMenuButton<String>(
                    onSelected: (acao) {
                      if (acao == 'editar') _editarServico(context, documento: doc);
                      if (acao == 'ativar') _alterarAtivo(context, doc, true);
                      if (acao == 'desativar') _alterarAtivo(context, doc, false);
                      if (acao == 'excluir') _excluirServico(context, doc);
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(value: 'editar', child: Text('Editar')),
                      PopupMenuItem(value: ativo ? 'desativar' : 'ativar', child: Text(ativo ? 'Desativar' : 'Ativar')),
                      const PopupMenuItem(
                        value: 'excluir',
                        child: Row(
                          children: [
                            Icon(Icons.delete_outline, color: Colors.red),
                            SizedBox(width: 8),
                            Text('Excluir', style: TextStyle(color: Colors.red)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          )),
        ]);
      },
    );
  }
}

// ---------- Perfil da micropigmentadora ----------
class ProfilePage extends StatelessWidget {
  final VoidCallback onAgendar;
  const ProfilePage({super.key, required this.onAgendar});

  static const bordo = Color(0xFF49000E);
  static const fundo = Color(0xFFFAF5F1);

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        const Text(
          'Studio Kell Napoleão',
          style: TextStyle(
            color: bordo,
            fontSize: 24,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 6),
        const Text('Realce sua beleza natural.'),
        const SizedBox(height: 18),
        ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final bool isMobile = constraints.maxWidth < 600;

              final Widget apresentacao = Padding(
                padding: const EdgeInsets.all(14),
                child: SizedBox(
                  width: isMobile ? double.infinity : constraints.maxWidth * 0.54,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Kell Napoleão',
                        style: TextStyle(
                          color: bordo,
                          fontSize: 21,
                          fontWeight: FontWeight.bold,
                          height: 1.1,
                        ),
                      ),
                      const SizedBox(height: 5),
                      const Text(
                        'Micropigmentadora',
                        style: TextStyle(
                          color: bordo,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Atuo na área da beleza desde 2020, como especialista em micropigmentação de sobrancelhas e lábios. Ao longo da minha trajetória, realizei mais de +1000 procedimentos e formei mais de 100 alunas, sempre prezando pela naturalidade, pela segurança e pelo respeito às características de cada cliente.',
                        style: TextStyle(
                          color: bordo,
                          fontSize: 13,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: onAgendar,
                        style: FilledButton.styleFrom(
                          backgroundColor: bordo,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 10,
                          ),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.calendar_month_outlined, size: 17),
                            SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                'Agendar horário',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );

              final Widget imagem = Image.asset(
                'assets/banner_inicio.jpg',
                width: isMobile ? double.infinity : null,
                fit: BoxFit.contain,
                alignment: isMobile ? Alignment.center : Alignment.centerRight,
              );

              if (isMobile) {
                return Container(
                  color: fundo,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      apresentacao,
                      imagem,
                    ],
                  ),
                );
              }

              return Stack(
                children: [
                  const Positioned.fill(
                    child: ColoredBox(color: Color(0xFFFAF5F1)),
                  ),
                  Positioned.fill(child: imagem),
                  apresentacao,
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 24),

// Serviços cadastrados e ativos no painel administrativo.
        const Text(
          'Nossos serviços',
          style: TextStyle(
            color: bordo,
            fontSize: 21,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 10),
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance
              .collection('servicos')
              .where('ativo', isEqualTo: true)
              .snapshots(),
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'Não foi possível carregar os serviços. Tente novamente mais tarde.',
                  ),
                ),
              );
            }

            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Padding(
                padding: EdgeInsets.all(24),
                child: Center(
                  child: CircularProgressIndicator(color: bordo),
                ),
              );
            }

            final servicos = snapshot.data?.docs
                .map(Service.fromDocument)
                .toList() ??
                [];
            servicos.sort(
                  (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
            );

            if (servicos.isEmpty) {
              return const Card(
                color: Colors.white,
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'No momento, não há serviços disponíveis para agendamento.',
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }

            return Column(
              children: [
                for (final servico in servicos)
                  Card(
                    color: Colors.white,
                    margin: const EdgeInsets.only(bottom: 10),
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      leading: const CircleAvatar(
                        backgroundColor: Color(0xFFF2E3DA),
                        child: Icon(
                          Icons.spa_outlined,
                          color: bordo,
                        ),
                      ),
                      title: Text(
                        servico.name,
                        style: const TextStyle(
                          color: bordo,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Padding(
                        padding: const EdgeInsets.only(top: 5),
                        child: Text(
                          '${servico.category} • ${servico.minutes} min',
                        ),
                      ),
                      trailing: Text(
                        brl(servico.price),
                        style: const TextStyle(
                          color: bordo,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 14),
        const Text(
          'Localização',
          style: TextStyle(
            color: bordo,
            fontSize: 21,
            fontWeight: FontWeight.bold,
          ),
        ),
        const ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.location_on_outlined, color: bordo),
          title: Text('São José Operário'),
        ),
      ],
    );
  }
}

// ---------- Escolha de serviço, data e horário ----------
class BookPage extends StatefulWidget {
  final VoidCallback onBooked;
  const BookPage({super.key, required this.onBooked});
  @override
  State<BookPage> createState() => _BookPageState();
}

class _BookPageState extends State<BookPage> {
  String? serviceId;
  DateTime date = DateTime.now().add(const Duration(days: 1));
  DateTime? slot;

  List<DateTime> get slots => [
    for (var h = 9; h <= 17; h++)
      if (h != 12) DateTime(date.year, date.month, date.day, h)
  ];

  Future<void> pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: date,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 90)),
      selectableDayPredicate: (d) => d.weekday != DateTime.sunday,
    );
    if (d != null) {
      setState(() {
        date = d;
        slot = null;
      });
    }
  }
  Future<void> next(Service service) async {
    if (slot == null) return;
    final ok = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => PaymentPage(service: service, when: slot!),
      ),
    );
    if (ok == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Solicitação de agendamento enviada.')),
      );
      widget.onBooked();
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('servicos')
          .where('ativo', isEqualTo: true)
          .snapshots(),
      builder: (context, servicosSnapshot) {
        if (servicosSnapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator(color: Color(0xFF49000E)));
        }
        if (servicosSnapshot.hasError) {
          return const Center(child: Text('Não foi possível carregar os serviços.'));
        }
        final servicos = (servicosSnapshot.data?.docs ?? [])
            .map(Service.fromDocument).toList();
        servicos.sort((a, b) => a.name.compareTo(b.name));
        if (servicos.isEmpty) {
          return const Center(child: Padding(
            padding: EdgeInsets.all(24),
            child: Text('No momento não há serviços disponíveis para agendamento.', textAlign: TextAlign.center),
          ));
        }
        final encontrados = servicos.where((s) => s.id == serviceId).toList();
        final selecionado = encontrados.isNotEmpty ? encontrados.first : servicos.first;
        final dataSelecionada = chaveData(date);

        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance
              .collection('bloqueios')
              .where('data', isEqualTo: dataSelecionada)
              .snapshots(),
          builder: (context, bloqueiosSnapshot) {
            if (bloqueiosSnapshot.hasError) {
              return const Center(child: Text('Não foi possível carregar a disponibilidade.'));
            }
            final bloqueios = bloqueiosSnapshot.data?.docs ?? [];
            final diaBloqueado = bloqueios.any((doc) => doc.data()['tipo'] == 'dia');
            final horasBloqueadas = bloqueios
                .where((doc) => doc.data()['tipo'] == 'hora')
                .map((doc) => doc.data()['hora'] as String?)
                .whereType<String>().toSet();

            return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: FirebaseFirestore.instance
                  .collection('horarios')
                  .where('data', isEqualTo: dataSelecionada)
                  .snapshots(),
              builder: (context, horariosSnapshot) {
                if (horariosSnapshot.hasError) {
                  return const Center(child: Text('Não foi possível carregar os horários.'));
                }
                final ocupados = horariosSnapshot.data?.docs
                    .map((doc) => doc.data()['hora'] as String?)
                    .whereType<String>().toSet() ?? <String>{};

                return ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    DropdownButtonFormField<Service>(
                      initialValue: selecionado,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Serviço', border: OutlineInputBorder()),
                      items: [
                        for (final s in servicos)
                          DropdownMenuItem(value: s, child: Text('${s.name} • ${brl(s.price)}', overflow: TextOverflow.ellipsis)),
                      ],
                      onChanged: (s) => setState(() {
                        serviceId = s?.id;
                        slot = null;
                      }),
                    ),
                    const SizedBox(height: 8),
                    Text('${selecionado.minutes} minutos de duração', style: const TextStyle(color: Colors.black54)),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: pickDate,
                      icon: const Icon(Icons.calendar_month),
                      label: Text('${two(date.day)}/${two(date.month)}/${date.year}'),
                    ),
                    const SizedBox(height: 16),
                    const Text('Horários disponíveis', style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    if (bloqueiosSnapshot.connectionState == ConnectionState.waiting)
                      const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator()))
                    else if (diaBloqueado)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 18),
                        child: Text('Não há atendimento disponível nesta data.', style: TextStyle(color: Colors.redAccent)),
                      )
                    else if (horariosSnapshot.connectionState == ConnectionState.waiting)
                        const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator()))
                      else
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final horario in slots)
                              ChoiceChip(
                                label: Text('${two(horario.hour)}:00'),
                                selected: slot == horario,
                                onSelected: (ocupados.contains('${two(horario.hour)}:00') ||
                                    horasBloqueadas.contains('${two(horario.hour)}:00'))
                                    ? null : (_) => setState(() => slot = horario),
                              ),
                          ],
                        ),
                    const SizedBox(height: 20),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF2E3DA),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFE4D1C7)),
                      ),
                      child: const Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.access_time, color: Color(0xFF49000E), size: 21),
                          SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Atenção ao horário. Pedimos pontualidade. '
                              'A tolerância máxima para atrasos é de 20 minutos.',
                              style: TextStyle(
                                color: Color(0xFF49000E),
                                height: 1.4,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: slot == null || diaBloqueado ? null : () => next(selecionado),
                      child: const Text('Continuar para pagamento'),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }
}

// ---------- Pagamento via Pix Asaas (sinal de 50%) ----------
class PaymentPage extends StatefulWidget {
  final Service service;
  final DateTime when;
  final String? existingAgendamentoId;
  const PaymentPage({super.key, required this.service, required this.when, this.existingAgendamentoId});

  @override
  State<PaymentPage> createState() => _PaymentPageState();
}

class _PaymentPageState extends State<PaymentPage> {
  static const String workerUrl = 'https://kn-pagamentos.kevinitalo.workers.dev';
  bool salvando = false;
  String? erro;
  String? agendamentoId;
  String? pagamentoId;
  String? pixPayload;
  String? qrBase64;
  String? expiracao;

  @override
  void initState() {
    super.initState();
    agendamentoId = widget.existingAgendamentoId;

    if (agendamentoId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _recuperarPixExistente();
      });
    }
  }

  Future<void> _recuperarPixExistente() async {
    if (agendamentoId == null || !mounted) return;

    try {
      final doc = await FirebaseFirestore.instance
          .collection('agendamentos')
          .doc(agendamentoId)
          .get();

      if (!mounted || !doc.exists) return;

      final status = doc.data()?['status'];

      // Só recupera o Pix se o pagamento ainda estiver pendente.
      if (status == 'aguardando_pagamento') {
        await gerarPix();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          erro = 'Não foi possível recuperar o Pix. Tente novamente.';
        });
      }
    }
  }

  double get deposit => double.parse((widget.service.price * 0.5).toStringAsFixed(2));

  Future<Map<String, dynamic>> _chamarWorker({
    required String caminho,
    required Map<String, dynamic> dados,
  }) async {
    final usuario = FirebaseAuth.instance.currentUser;
    if (usuario == null) throw Exception('Sua sessão expirou. Entre novamente.');
    final token = await usuario.getIdToken();
    final cliente = HttpClient();
    try {
      final requisicao = await cliente.postUrl(Uri.parse('$workerUrl$caminho'));
      requisicao.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      requisicao.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      requisicao.write(jsonEncode(dados));
      final resposta = await requisicao.close();
      final texto = await resposta.transform(utf8.decoder).join();
      Map<String, dynamic> resultado;
      try {
        resultado = jsonDecode(texto) as Map<String, dynamic>;
      } catch (_) {
        throw Exception('O servidor de pagamento retornou uma resposta inválida.');
      }
      if (resposta.statusCode < 200 || resposta.statusCode >= 300 || resultado['ok'] != true) {
        throw Exception(resultado['error']?.toString() ?? 'Não foi possível gerar o Pix.');
      }
      return resultado;
    } finally {
      cliente.close(force: true);
    }
  }

  Future<void> _reservarHorario() async {
    final usuario = FirebaseAuth.instance.currentUser;
    if (usuario == null) throw StateError('Sua sessão expirou. Entre novamente.');
    final banco = FirebaseFirestore.instance;
    final quantidadeHoras = (widget.service.minutes / 60).ceil();
    final referenciasHorarios = List.generate(
      quantidadeHoras,
          (indice) => banco.collection('horarios').doc(
        chaveHorario(widget.when.add(Duration(hours: indice))),
      ),
    );
    final referenciaAgendamento = banco.collection('agendamentos').doc();

    await banco.runTransaction((transacao) async {
      final horariosExistentes = <DocumentSnapshot<Map<String, dynamic>>>[];
      final reservasRemarcacao = <DocumentSnapshot<Map<String, dynamic>>>[];
      final bloqueiosExistentes = <DocumentSnapshot<Map<String, dynamic>>>[];
      final referenciaDia = banco.collection('bloqueios').doc('dia_${chaveData(widget.when)}');
      final referenciasBloqueiosHora = List.generate(
        quantidadeHoras,
            (indice) => banco.collection('bloqueios').doc(
          'hora_${chaveData(widget.when)}_${two(widget.when.add(Duration(hours: indice)).hour)}',
        ),
      );
      bloqueiosExistentes.add(await transacao.get(referenciaDia));
      for (final referencia in referenciasBloqueiosHora) {
        bloqueiosExistentes.add(await transacao.get(referencia));
      }
      for (final referencia in referenciasHorarios) {
        horariosExistentes.add(await transacao.get(referencia));
      }
      for (final referencia in referenciasHorarios) {
        reservasRemarcacao.add(await transacao.get(
          banco.collection('reservas_remarcacao').doc(referencia.id),
        ));
      }
      if (bloqueiosExistentes.any((d) => d.exists)) {
        throw StateError('Este dia ou horário está bloqueado. Escolha outro.');
      }
      if (horariosExistentes.any((d) => d.exists)) {
        throw StateError('Este horário acabou de ser reservado. Escolha outro.');
      }
      if (reservasRemarcacao.any((d) => d.exists)) {
        throw StateError('Este horário está reservado temporariamente para uma remarcação. Escolha outro.');
      }
      for (var i = 0; i < referenciasHorarios.length; i++) {
        final horario = widget.when.add(Duration(hours: i));
        transacao.set(referenciasHorarios[i], {
          'data': chaveData(horario),
          'hora': '${two(horario.hour)}:00',
          'agendamentoId': referenciaAgendamento.id,
          'criadoEm': FieldValue.serverTimestamp(),
        });
      }
      transacao.set(referenciaAgendamento, {
        'uid': usuario.uid,
        'servico': widget.service.name,
        'duracaoMinutos': widget.service.minutes,
        'valorTotal': widget.service.price,
        'valorSinal': deposit,
        'dataHora': Timestamp.fromDate(widget.when),
        'status': 'aguardando_pagamento',
        'pixCriadoEm': FieldValue.serverTimestamp(),
        'pagamentoExpiraEm': Timestamp.fromDate(
          DateTime.now().add(const Duration(minutes: 30)),
        ),
        'criadoEm': FieldValue.serverTimestamp(),
      });
    });
    agendamentoId = referenciaAgendamento.id;
  }

  Future<void> gerarPix() async {
    if (salvando) return;
    setState(() { salvando = true; erro = null; });
    try {
      if (agendamentoId == null) await _reservarHorario();
      final resultado = await _chamarWorker(
        caminho: '/criar-pix',
        dados: {'agendamentoId': agendamentoId},
      );
      if (!mounted) return;
      setState(() {
        pagamentoId = resultado['paymentId']?.toString();
        pixPayload = resultado['payload']?.toString();
        qrBase64 = resultado['encodedImage']?.toString();
        expiracao = resultado['expirationDate']?.toString();
      });
    } on StateError catch (e) {
      if (mounted) setState(() => erro = e.message);
    } on FirebaseException catch (e) {
      if (mounted) {
        setState(() => erro = e.code == 'permission-denied'
            ? 'O Firestore bloqueou a reserva. Confira as regras de segurança.'
            : 'Não foi possível reservar o horário. Tente novamente.');
      }
    } catch (e) {
      if (mounted) setState(() => erro = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => salvando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final conteudo = List<Widget>.of([
      Card(child: ListTile(
        title: Text(widget.service.name),
        subtitle: Text(fmt(widget.when)),
        trailing: Text(brl(widget.service.price)),
      )),
      const SizedBox(height: 12),
      Text('Sinal de 50%: ${brl(deposit)}',
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
      Text('Restante de 50%: ${brl(widget.service.price - deposit)}'),
      const Text('O pagamento do sinal confirma e garante a reserva do seu horário. O valor restante será informado pela Kell e deverá ser pago no dia da realização do procedimento. ATENÇÃO: O valor do sinal não é reembolsável em caso de cancelamento ou atraso que impossibilite a realização do procedimento.'),
      const SizedBox(height: 18),
    ]);

    if (agendamentoId != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Pagamento Pix')),
        body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance.collection('agendamentos').doc(agendamentoId).snapshots(),
          builder: (context, snapshot) {
            final status = snapshot.data?.data()?['status'];
            if (status == 'cancelado') {
              return ListView(padding: const EdgeInsets.all(16), children: [
                ...conteudo,
                const Icon(Icons.event_busy, color: Colors.red, size: 88),
                const Text('Prazo de pagamento encerrado', textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                const Text('O sinal Pix não foi identificado em até 30 minutos. Esta reserva foi cancelada e o horário voltou a ficar disponível.', textAlign: TextAlign.center),
                const SizedBox(height: 16),
                FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Entendi')),
              ]);
            }
            if (status == 'confirmado') {
              return ListView(padding: const EdgeInsets.all(16), children: [
                ...conteudo,
                const Icon(Icons.check_circle, color: Colors.green, size: 88),
                const Text('Pagamento confirmado!', textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                const Text('Seu horário está confirmado. Você pode voltar para Meus horários.', textAlign: TextAlign.center),
                const SizedBox(height: 16),
                FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Concluir')),
              ]);
            }
            return ListView(padding: const EdgeInsets.all(16), children: [
              ...conteudo,
              if (qrBase64 != null && pixPayload != null) ...[
                const Text('Escaneie o QR Code ou copie o código Pix:', textAlign: TextAlign.center),
                const SizedBox(height: 12),
                Center(child: Image.memory(base64Decode(qrBase64!.replaceFirst(RegExp(r'^data:image/[^;]+;base64,'), '')), width: 230, height: 230)),
                const SizedBox(height: 12),
                SelectableText(pixPayload!, textAlign: TextAlign.center),
                OutlinedButton.icon(
                    onPressed: () => Clipboard.setData(ClipboardData(text: pixPayload!)),
                    icon: const Icon(Icons.copy), label: const Text('Copiar Pix Copia e Cola')),
                if (expiracao != null) Text('Válido até: $expiracao', textAlign: TextAlign.center),
                if (pagamentoId != null) Text('Código da cobrança: $pagamentoId', textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 11, color: Colors.black54)),
                const SizedBox(height: 12),
                const Text('Aguardando a confirmação automática. Esta tela será atualizada assim que o pagamento for confirmado. Caso a confirmação não ocorra em até 30 minutos, a reserva será cancelada e o horário reservado será liberado.', textAlign: TextAlign.center),
              ] else ...[
                const Text('O horário está reservado temporariamente enquanto geramos a cobrança Pix.', textAlign: TextAlign.center),
              ],
              if (erro != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(erro!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
              const SizedBox(height: 12),
              FilledButton(onPressed: salvando ? null : gerarPix, child: salvando
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : Text(qrBase64 == null ? 'Gerar cobrança Pix' : 'Gerar Pix novamente')),
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Voltar depois')),
            ]);
          },
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Pagamento Pix')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        ...conteudo,
        if (erro != null) Text(erro!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        FilledButton(onPressed: salvando ? null : gerarPix, child: salvando
            ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
            : const Text('Reservar horário e gerar Pix')),
      ]),
    );
  }
}

// ---------- Serviço de remarcação ----------
class RemarcacaoService {
  static final banco = FirebaseFirestore.instance;

  static List<DateTime> _horas(DateTime inicio, int duracao) {
    final quantidade = (duracao / 60).ceil();
    return List.generate(quantidade, (i) => inicio.add(Duration(hours: i)));
  }

  static List<DocumentReference<Map<String, dynamic>>> _refs(
      String colecao, DateTime inicio, int duracao,
      ) => _horas(inicio, duracao)
      .map((d) => banco.collection(colecao).doc(chaveHorario(d)))
      .toList();

  static List<DocumentReference<Map<String, dynamic>>> _bloqueios(
      DateTime inicio, int duracao,
      ) {
    final refs = <DocumentReference<Map<String, dynamic>>>[
      banco.collection('bloqueios').doc('dia_${chaveData(inicio)}'),
    ];
    for (final d in _horas(inicio, duracao)) {
      refs.add(banco.collection('bloqueios').doc(
        'hora_${chaveData(d)}_${two(d.hour)}',
      ));
    }
    return refs;
  }

  static Future<void> solicitar({
    required String agendamentoId,
    required Map<String, dynamic> dados,
    required DateTime novaData,
    required String uid,
  }) async {
    final duracao = (dados['duracaoMinutos'] as num?)?.toInt() ?? 60;
    final req = banco.collection('solicitacoes_remarcacao').doc();
    final refsHold = _refs('reservas_remarcacao', novaData, duracao);
    final refsOcupados = _refs('horarios', novaData, duracao);
    final refsBloqueio = _bloqueios(novaData, duracao);
    final refAgendamento = banco.collection('agendamentos').doc(agendamentoId);
    final refNotificacao = banco.collection('notificacoes').doc();

    final pendentes = await banco.collection('solicitacoes_remarcacao')
        .where('uid', isEqualTo: uid)
        .where('agendamentoId', isEqualTo: agendamentoId)
        .where('status', whereIn: ['aguardando_admin', 'aguardando_cliente'])
        .limit(1).get();
    if (pendentes.docs.isNotEmpty) {
      throw StateError('Este agendamento já possui uma solicitação em andamento.');
    }

    await banco.runTransaction((tx) async {
      final ag = await tx.get(refAgendamento);
      final ocupados = <DocumentSnapshot<Map<String, dynamic>>>[];
      final holds = <DocumentSnapshot<Map<String, dynamic>>>[];
      final bloqueios = <DocumentSnapshot<Map<String, dynamic>>>[];
      for (final r in refsOcupados) { ocupados.add(await tx.get(r)); }
      for (final r in refsHold) { holds.add(await tx.get(r)); }
      for (final r in refsBloqueio) { bloqueios.add(await tx.get(r)); }

      if (!ag.exists || ag.data()?['uid'] != uid || ag.data()?['status'] != 'confirmado') {
        throw StateError('Este agendamento não está disponível para remarcação.');
      }
      if (bloqueios.any((d) => d.exists)) {
        throw StateError('A data ou o horário escolhido está bloqueado.');
      }
      if (ocupados.any((d) => d.exists)) {
        throw StateError('Este horário já está ocupado. Escolha outro.');
      }
      if (holds.any((d) => d.exists)) {
        throw StateError('Este horário está reservado temporariamente. Escolha outro.');
      }

      tx.set(req, {
        'uid': uid,
        'agendamentoId': agendamentoId,
        'servico': dados['servico'] ?? 'Serviço',
        'dataHoraAtual': ag.data()!['dataHora'],
        'dataHoraSolicitada': Timestamp.fromDate(novaData),
        'duracaoMinutos': duracao,
        'status': 'aguardando_admin',
        'criadoEm': FieldValue.serverTimestamp(),
        'atualizadoEm': FieldValue.serverTimestamp(),
      });
      for (var i = 0; i < refsHold.length; i++) {
        final d = novaData.add(Duration(hours: i));
        tx.set(refsHold[i], {
          'uid': uid,
          'agendamentoId': agendamentoId,
          'solicitacaoId': req.id,
          'data': chaveData(d),
          'hora': '${two(d.hour)}:00',
          'criadoEm': FieldValue.serverTimestamp(),
        });
      }
      tx.set(refNotificacao, {
        'destinatarioTipo': 'admin', 'destinatarioUid': '',
        'solicitacaoId': req.id,
        'titulo': 'Nova solicitação de remarcação',
        'mensagem': 'Um cliente solicitou remarcar ${dados['servico'] ?? 'um serviço'} para ${fmt(novaData)}.',
        'lida': false, 'criadoEm': FieldValue.serverTimestamp(),
      });
    });
  }

  static Future<void> _finalizar({
    required DocumentReference<Map<String, dynamic>> refSolicitacao,
    required Map<String, dynamic> solicitacao,
    required DateTime destino,
    required bool admin,
  }) async {
    final uid = solicitacao['uid'] as String;
    final agId = solicitacao['agendamentoId'] as String;
    final duracao = (solicitacao['duracaoMinutos'] as num?)?.toInt() ?? 60;
    final refAg = banco.collection('agendamentos').doc(agId);
    final oldDateValue = solicitacao['dataHoraAtual'];
    if (oldDateValue is! Timestamp) throw StateError('Data original inválida.');
    final oldDate = oldDateValue.toDate();
    final oldRefs = _refs('horarios', oldDate, duracao);
    final newRefs = _refs('reservas_remarcacao', destino, duracao);
    final destinoOcupadoRefs = _refs('horarios', destino, duracao);
    final bloqueios = _bloqueios(destino, duracao);
    final notif = banco.collection('notificacoes').doc();

    await banco.runTransaction((tx) async {
      final reqSnap = await tx.get(refSolicitacao);
      final agSnap = await tx.get(refAg);
      final oldSnaps = <DocumentSnapshot<Map<String, dynamic>>>[];
      final holdSnaps = <DocumentSnapshot<Map<String, dynamic>>>[];
      final destinoOcupadoSnaps = <DocumentSnapshot<Map<String, dynamic>>>[];
      final blockSnaps = <DocumentSnapshot<Map<String, dynamic>>>[];
      for (final r in oldRefs) { oldSnaps.add(await tx.get(r)); }
      for (final r in newRefs) { holdSnaps.add(await tx.get(r)); }
      for (final r in destinoOcupadoRefs) { destinoOcupadoSnaps.add(await tx.get(r)); }
      for (final r in bloqueios) { blockSnaps.add(await tx.get(r)); }

      if (!reqSnap.exists || !agSnap.exists) throw StateError('Solicitação ou agendamento não encontrado.');
      final statusEsperado = admin ? 'aguardando_admin' : 'aguardando_cliente';
      if (reqSnap.data()?['status'] != statusEsperado) throw StateError('Esta solicitação já foi processada.');
      if (agSnap.data()?['uid'] != uid) throw StateError('Agendamento não pertence ao cliente.');
      if (holdSnaps.any((d) => !d.exists || d.data()?['solicitacaoId'] != refSolicitacao.id)) {
        throw StateError('A reserva temporária expirou ou não está mais disponível.');
      }
      if (destinoOcupadoSnaps.any((d) => d.exists)) throw StateError('O horário escolhido já foi ocupado.');
      if (blockSnaps.any((d) => d.exists)) throw StateError('O horário escolhido foi bloqueado.');

      for (final r in oldRefs) { tx.delete(r); }
      for (var i = 0; i < newRefs.length; i++) {
        final d = destino.add(Duration(hours: i));
        final refHorario = banco.collection('horarios').doc(chaveHorario(d));
        tx.set(refHorario, {
          'data': chaveData(d), 'hora': '${two(d.hour)}:00',
          'agendamentoId': agId, 'criadoEm': FieldValue.serverTimestamp(),
        });
        tx.delete(newRefs[i]);
      }
      tx.update(refAg, {
        'dataHora': Timestamp.fromDate(destino),
        'ultimaRemarcacaoId': refSolicitacao.id,
        'atualizadoEm': FieldValue.serverTimestamp(),
      });
      tx.update(refSolicitacao, {
        'status': 'concluida', 'atualizadoEm': FieldValue.serverTimestamp(),
      });
      tx.set(notif, {
        'destinatarioTipo': admin ? 'cliente' : 'admin',
        'destinatarioUid': admin ? uid : '',
        'solicitacaoId': refSolicitacao.id,
        'titulo': 'Remarcação confirmada',
        'mensagem': 'O agendamento de ${solicitacao['servico'] ?? 'serviço'} foi remarcado para ${fmt(destino)}.',
        'lida': false, 'criadoEm': FieldValue.serverTimestamp(),
      });
    });
  }

  static Future<void> aceitarPedido(
      DocumentReference<Map<String, dynamic>> ref,
      Map<String, dynamic> dados,
      ) async {
    final ts = dados['dataHoraSolicitada'];
    if (ts is! Timestamp) throw StateError('Data solicitada inválida.');
    await _finalizar(refSolicitacao: ref, solicitacao: dados, destino: ts.toDate(), admin: true);
  }

  static Future<void> aceitarProposta(
      DocumentReference<Map<String, dynamic>> ref,
      Map<String, dynamic> dados,
      ) async {
    final ts = dados['dataHoraProposta'];
    if (ts is! Timestamp) throw StateError('Proposta inválida.');
    await _finalizar(refSolicitacao: ref, solicitacao: dados, destino: ts.toDate(), admin: false);
  }

  static Future<void> _liberar({
    required DocumentReference<Map<String, dynamic>> ref,
    required Map<String, dynamic> dados,
    required String novoStatus,
    required bool admin,
  }) async {
    final duracao = (dados['duracaoMinutos'] as num?)?.toInt() ?? 60;
    final ts = admin ? dados['dataHoraSolicitada'] : dados['dataHoraProposta'];
    if (ts is! Timestamp) throw StateError('Data da reserva temporária inválida.');
    final destino = ts.toDate();
    final holds = _refs('reservas_remarcacao', destino, duracao);
    final notif = banco.collection('notificacoes').doc();
    await banco.runTransaction((tx) async {
      final req = await tx.get(ref);
      final snaps = <DocumentSnapshot<Map<String, dynamic>>>[];
      for (final r in holds) { snaps.add(await tx.get(r)); }
      if (!req.exists) throw StateError('Solicitação não encontrada.');
      for (var i = 0; i < holds.length; i++) {
        if (snaps[i].exists && snaps[i].data()?['solicitacaoId'] == ref.id) tx.delete(holds[i]);
      }
      tx.update(ref, {'status': novoStatus, 'atualizadoEm': FieldValue.serverTimestamp()});
      tx.set(notif, {
        'destinatarioTipo': admin ? 'cliente' : 'admin',
        'destinatarioUid': admin ? dados['uid'] : '',
        'solicitacaoId': ref.id,
        'titulo': admin ? 'Solicitação de remarcação recusada' : 'Proposta recusada',
        'mensagem': admin ? 'A Kell não pôde aceitar a solicitação de remarcação.' : 'O cliente não aceitou a nova data sugerida.',
        'lida': false, 'criadoEm': FieldValue.serverTimestamp(),
      });
    });
  }

  static Future<void> recusarPedido(DocumentReference<Map<String, dynamic>> r, Map<String, dynamic> d) =>
      _liberar(ref: r, dados: d, novoStatus: 'recusada', admin: true);
  static Future<void> recusarProposta(DocumentReference<Map<String, dynamic>> r, Map<String, dynamic> d) =>
      _liberar(ref: r, dados: d, novoStatus: 'recusada', admin: false);

  static Future<void> proporOutroHorario({
    required DocumentReference<Map<String, dynamic>> ref,
    required Map<String, dynamic> dados,
    required DateTime proposta,
  }) async {
    final duracao = (dados['duracaoMinutos'] as num?)?.toInt() ?? 60;
    final anterior = dados['dataHoraSolicitada'];
    if (anterior is! Timestamp) throw StateError('Solicitação inválida.');
    final holdsAntigos = _refs('reservas_remarcacao', anterior.toDate(), duracao);
    final holdsNovos = _refs('reservas_remarcacao', proposta, duracao);
    final ocupados = _refs('horarios', proposta, duracao);
    final bloqueios = _bloqueios(proposta, duracao);
    final notif = banco.collection('notificacoes').doc();

    await banco.runTransaction((tx) async {
      final req = await tx.get(ref);
      final antigos = <DocumentSnapshot<Map<String, dynamic>>>[];
      final novos = <DocumentSnapshot<Map<String, dynamic>>>[];
      final ocupadosSnap = <DocumentSnapshot<Map<String, dynamic>>>[];
      final bloqueiosSnap = <DocumentSnapshot<Map<String, dynamic>>>[];
      for (final r in holdsAntigos) { antigos.add(await tx.get(r)); }
      for (final r in holdsNovos) { novos.add(await tx.get(r)); }
      for (final r in ocupados) { ocupadosSnap.add(await tx.get(r)); }
      for (final r in bloqueios) { bloqueiosSnap.add(await tx.get(r)); }
      if (!req.exists || req.data()?['status'] != 'aguardando_admin') throw StateError('Esta solicitação já foi processada.');
      if (ocupadosSnap.any((d) => d.exists) || bloqueiosSnap.any((d) => d.exists)) throw StateError('A data sugerida está ocupada ou bloqueada.');
      if (novos.any((d) => d.exists)) throw StateError('A data sugerida está reservada temporariamente.');
      for (var i = 0; i < holdsAntigos.length; i++) {
        if (antigos[i].exists && antigos[i].data()?['solicitacaoId'] == ref.id) tx.delete(holdsAntigos[i]);
      }
      for (var i = 0; i < holdsNovos.length; i++) {
        final d = proposta.add(Duration(hours: i));
        tx.set(holdsNovos[i], {
          'uid': dados['uid'], 'agendamentoId': dados['agendamentoId'],
          'solicitacaoId': ref.id, 'data': chaveData(d),
          'hora': '${two(d.hour)}:00', 'criadoEm': FieldValue.serverTimestamp(),
        });
      }
      tx.update(ref, {
        'status': 'aguardando_cliente',
        'dataHoraProposta': Timestamp.fromDate(proposta),
        'atualizadoEm': FieldValue.serverTimestamp(),
      });
      tx.set(notif, {
        'destinatarioTipo': 'cliente', 'destinatarioUid': dados['uid'],
        'solicitacaoId': ref.id, 'titulo': 'A Kell sugeriu outro horário',
        'mensagem': 'Foi sugerida uma nova data: ${fmt(proposta)}. Confira em Meus horários.',
        'lida': false, 'criadoEm': FieldValue.serverTimestamp(),
      });
    });
  }
}

// ---------- Diálogo de escolha de data/horário ----------
class _DialogHorarioRemarcacao extends StatefulWidget {
  final int duracao;
  const _DialogHorarioRemarcacao({required this.duracao});
  @override
  State<_DialogHorarioRemarcacao> createState() => _DialogHorarioRemarcacaoState();
}

class _DialogHorarioRemarcacaoState extends State<_DialogHorarioRemarcacao> {
  DateTime data = DateTime.now().add(const Duration(days: 1));
  String? hora;
  static const horas = ['09:00','10:00','11:00','13:00','14:00','15:00','16:00','17:00'];
  bool cabe(String h) {
    final inicio = int.parse(h.substring(0,2));
    final qtd = (widget.duracao / 60).ceil();
    for (var i=0; i<qtd; i++) { if (inicio+i == 12 || inicio+i > 17) return false; }
    return true;
  }
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Escolher novo horário'),
    content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      OutlinedButton.icon(
          onPressed: () async {
            final d = await showDatePicker(context: context, initialDate: data,
                firstDate: DateTime.now(), lastDate: DateTime.now().add(const Duration(days: 90)),
                selectableDayPredicate: (d) => d.weekday != DateTime.sunday);
            if (d != null) setState(() { data=d; hora=null; });
          }, icon: const Icon(Icons.calendar_month),
          label: Text('${two(data.day)}/${two(data.month)}/${data.year}')),
      DropdownButtonFormField<String>(
          initialValue: hora, decoration: const InputDecoration(labelText: 'Horário'),
          items: [for (final h in horas.where(cabe)) DropdownMenuItem(value:h, child:Text(h))],
          onChanged: (v) => setState(() => hora=v)),
      const SizedBox(height: 8), Text('${widget.duracao} minutos de duração.'),
    ]),
    actions: [
      TextButton(onPressed:()=>Navigator.pop(context), child:const Text('Cancelar')),
      FilledButton(onPressed: hora==null ? null : () {
        final h=int.parse(hora!.substring(0,2));
        Navigator.pop(context, DateTime(data.year,data.month,data.day,h));
      }, child: const Text('Confirmar')),
    ],
  );
}

// ---------- Remarcações no painel administrativo ----------
class AdminReschedulePage extends StatelessWidget {
  const AdminReschedulePage({super.key});
  static const bordo = Color(0xFF49000E);

  Future<void> _acao(BuildContext context, Future<void> Function() executar) async {
    try {
      await executar();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Operação realizada com sucesso.')),
        );
      }
    } on StateError catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } on FirebaseException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(e.code == 'permission-denied' ? 'Permissão negada. Atualize as regras do Firestore.' : 'Não foi possível concluir a operação.'),
        ));
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Ocorreu um erro ao processar a remarcação.')),
        );
      }
    }
  }

  Future<void> _propor(BuildContext context, DocumentReference<Map<String,dynamic>> ref, Map<String,dynamic> dados) async {
    final duracao = (dados['duracaoMinutos'] as num?)?.toInt() ?? 60;
    final nova = await showDialog<DateTime>(context: context, builder: (_) => _DialogHorarioRemarcacao(duracao:duracao));
    if (nova == null || !context.mounted) return;
    await _acao(context, () => RemarcacaoService.proporOutroHorario(ref:ref,dados:dados,proposta:nova));
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(
    stream: FirebaseFirestore.instance.collection('solicitacoes_remarcacao').snapshots(),
    builder: (context, snapshot) {
      if (snapshot.hasError) return const Center(child: Text('Não foi possível carregar as solicitações.'));
      if (snapshot.connectionState == ConnectionState.waiting) return const Center(child:CircularProgressIndicator());
      final docs = snapshot.data?.docs.where((d) => ['aguardando_admin','aguardando_cliente'].contains(d.data()['status'])).toList() ?? [];
      docs.sort((a,b) {
        final aa=a.data()['criadoEm']; final bb=b.data()['criadoEm'];
        if (aa is Timestamp && bb is Timestamp) return bb.compareTo(aa); return 0;
      });
      if (docs.isEmpty) return const Center(child:Text('Nenhuma solicitação de remarcação pendente.'));
      return ListView(padding:const EdgeInsets.all(12), children:[
        const Padding(padding:EdgeInsets.all(8), child:Text('Solicitações de remarcação',style:TextStyle(fontSize:19,fontWeight:FontWeight.bold,color:bordo))),
        for (final doc in docs) Builder(builder:(context) {
          final d=doc.data(); final status=d['status'] as String? ?? '';
          final atual=d['dataHoraAtual']; final solicitada=d['dataHoraSolicitada']; final proposta=d['dataHoraProposta'];
          return Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(d['servico'] as String? ?? 'Serviço',style:const TextStyle(fontWeight:FontWeight.bold,color:bordo)),
            const SizedBox(height:6),
            Text('Data original: ${atual is Timestamp ? fmt(atual.toDate()) : '--'}'),
            Text('Pedido: ${solicitada is Timestamp ? fmt(solicitada.toDate()) : '--'}'),
            Text('Status: ${status == 'aguardando_admin' ? 'Aguardando análise' : 'Aguardando resposta do cliente'}'),
            if (proposta is Timestamp) Text('Proposta enviada: ${fmt(proposta.toDate())}'),
            if (status=='aguardando_admin') Wrap(spacing:8,runSpacing:4,children:[
              FilledButton(onPressed:()=>_acao(context,()=>RemarcacaoService.aceitarPedido(doc.reference,d)),child:const Text('Aceitar horário')),
              OutlinedButton(onPressed:()=>_propor(context,doc.reference,d),child:const Text('Sugerir outro')),
              TextButton(onPressed:()=>_acao(context,()=>RemarcacaoService.recusarPedido(doc.reference,d)),child:const Text('Recusar')),
            ]),
          ])));
        }),
      ]);
    },
  );
}

// ---------- Meus agendamentos e remarcações ----------
class MyBookingsPage extends StatelessWidget {
  const MyBookingsPage({super.key});
  static const bordo = Color(0xFF49000E);

  Future<void> _solicitar(BuildContext context, QueryDocumentSnapshot<Map<String,dynamic>> ag) async {
    final dados=ag.data();
    final duracao=(dados['duracaoMinutos'] as num?)?.toInt() ?? 60;
    final nova=await showDialog<DateTime>(context:context,builder:(_)=>_DialogHorarioRemarcacao(duracao:duracao));
    if (nova==null) return;
    final user=FirebaseAuth.instance.currentUser;
    if (user==null) return;
    try {
      await RemarcacaoService.solicitar(agendamentoId:ag.id,dados:dados,novaData:nova,uid:user.uid);
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Solicitação enviada à Kell. Aguarde a resposta.')));
    } on StateError catch(e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.message)));
    } on FirebaseException catch(e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.code=='permission-denied'?'As regras do Firestore ainda precisam ser atualizadas.':'Não foi possível solicitar a remarcação.')));
    } catch (_) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Ocorreu um erro. Tente novamente.')));
    }
  }

  Future<void> _continuarPagamento(BuildContext context, QueryDocumentSnapshot<Map<String,dynamic>> doc) async {
    final dados = doc.data();
    final dataHora = dados['dataHora'];
    if (dataHora is! Timestamp) return;
    final service = Service(
      dados['servico'] as String? ?? 'Procedimento',
      (dados['duracaoMinutos'] as num?)?.toInt() ?? 60,
      (dados['valorTotal'] as num?)?.toDouble() ?? 0,
      'Agendamento',
    );
    await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => PaymentPage(
      service: service,
      when: dataHora.toDate(),
      existingAgendamentoId: doc.id,
    )));
  }

  Future<void> _responderProposta(BuildContext context, QueryDocumentSnapshot<Map<String,dynamic>> req, bool aceitar) async {
    try {
      if (aceitar) {
        await RemarcacaoService.aceitarProposta(req.reference,req.data());
      } else {
        await RemarcacaoService.recusarProposta(req.reference,req.data());
      }
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(aceitar?'Nova data confirmada!':'Proposta recusada. Seu horário original foi mantido.')));
    } on StateError catch(e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.message)));
    } on FirebaseException catch(e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.code=='permission-denied'?'As regras do Firestore precisam ser atualizadas.':'Não foi possível responder à proposta.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final usuario = FirebaseAuth.instance.currentUser;
    if (usuario == null) {
      return const Center(child: Text('Entre na sua conta para ver os horários.'));
    }

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('agendamentos')
          .where('uid', isEqualTo: usuario.uid)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Center(child: Text('Não foi possível carregar seus agendamentos.'));
        }
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        final docs = snapshot.data?.docs.toList() ?? [];
        docs.sort((a, b) {
          final da = a.data()['dataHora'];
          final db = b.data()['dataHora'];
          if (da is Timestamp && db is Timestamp) return da.compareTo(db);
          return 0;
        });
        final agora = DateTime.now();
        final proximos = docs.where((doc) {
          final dados = doc.data();
          final status = dados['status'] as String? ?? '';
          final data = dados['dataHora'];
          return status != 'cancelado' &&
              (status == 'aguardando_pagamento' ||
                  (data is Timestamp && !data.toDate().isBefore(agora)));
        }).toList();
        final historico = docs.where((doc) {
          final dados = doc.data();
          final status = dados['status'] as String? ?? '';
          final data = dados['dataHora'];
          return status == 'cancelado' ||
              (data is Timestamp && data.toDate().isBefore(agora));
        }).toList()
          ..sort((a, b) {
            final da = a.data()['dataHora'];
            final db = b.data()['dataHora'];
            if (da is Timestamp && db is Timestamp) return db.compareTo(da);
            return 0;
          });

        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance
              .collection('solicitacoes_remarcacao')
              .where('uid', isEqualTo: usuario.uid)
              .snapshots(),
          builder: (context, rs) {
            final solicitacoes = rs.data?.docs ?? [];
            final pendentes = solicitacoes.where((req) =>
                ['aguardando_admin', 'aguardando_cliente'].contains(req.data()['status']));
            final encerradas = solicitacoes.where((req) =>
                ['concluida', 'recusada'].contains(req.data()['status']));

            return DefaultTabController(
              length: 2,
              child: Column(
                children: [
                  const Material(
                    color: Color(0xFFFAF5F1),
                    child: TabBar(
                      labelColor: bordo,
                      indicatorColor: bordo,
                      tabs: [
                        Tab(icon: Icon(Icons.event_available), text: 'Próximos'),
                        Tab(icon: Icon(Icons.history), text: 'Histórico'),
                      ],
                    ),
                  ),
                  Expanded(
                    child: TabBarView(
                      children: [
                        ListView(
                          padding: const EdgeInsets.all(12),
                          children: [
                            if (rs.hasError) const Text('Não foi possível carregar as solicitações.'),
                            if (pendentes.isNotEmpty)
                              const Padding(
                                padding: EdgeInsets.all(8),
                                child: Text('Solicitações de remarcação', style: TextStyle(
                                  fontSize: 18, fontWeight: FontWeight.bold, color: bordo,
                                )),
                              ),
                            for (final req in pendentes)
                              Card(
                                color: const Color(0xFFF2E3DA),
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(req.data()['servico'] as String? ?? 'Serviço', style: const TextStyle(fontWeight: FontWeight.bold, color: bordo)),
                                      Text('Status: ${req.data()['status'] == 'aguardando_admin' ? 'Aguardando análise da Kell' : 'Aguardando sua resposta'}'),
                                      if (req.data()['dataHoraProposta'] is Timestamp) ...[
                                        Text('Nova sugestão: ${fmt((req.data()['dataHoraProposta'] as Timestamp).toDate())}'),
                                        const SizedBox(height: 8),
                                        Wrap(spacing: 8, children: [
                                          FilledButton(onPressed: () => _responderProposta(context, req, true), child: const Text('Aceitar nova data')),
                                          OutlinedButton(onPressed: () => _responderProposta(context, req, false), child: const Text('Recusar proposta')),
                                        ]),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            const Padding(
                              padding: EdgeInsets.all(8),
                              child: Text('Meus próximos agendamentos', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: bordo)),
                            ),
                            if (proximos.isEmpty)
                              const Padding(padding: EdgeInsets.all(20), child: Text('Você não possui próximos agendamentos.', textAlign: TextAlign.center)),
                            for (final doc in proximos)
                              _cartaoAgendamento(context, doc),
                          ],
                        ),
                        ListView(
                          padding: const EdgeInsets.all(12),
                          children: [
                            const Padding(
                              padding: EdgeInsets.all(8),
                              child: Text('Seus procedimentos anteriores', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: bordo)),
                            ),
                            if (historico.isEmpty)
                              const Padding(padding: EdgeInsets.all(20), child: Text('Seu histórico aparecerá aqui após os atendimentos ou cancelamentos.', textAlign: TextAlign.center)),
                            for (final doc in historico)
                              _cartaoAgendamento(context, doc, mostrarRemarcar: false),
                            if (encerradas.isNotEmpty) ...[
                              const Padding(
                                padding: EdgeInsets.fromLTRB(8, 18, 8, 8),
                                child: Text('Solicitações de remarcação anteriores', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: bordo)),
                              ),
                              for (final req in encerradas)
                                Card(
                                  color: Colors.white,
                                  child: ListTile(
                                    leading: const Icon(Icons.event_repeat, color: bordo),
                                    title: Text(req.data()['servico'] as String? ?? 'Procedimento'),
                                    subtitle: Text(req.data()['status'] == 'concluida' ? 'Remarcação concluída' : 'Proposta recusada'),
                                    trailing: req.data()['dataHoraSolicitada'] is Timestamp
                                        ? Text(fmt((req.data()['dataHoraSolicitada'] as Timestamp).toDate()), textAlign: TextAlign.end, style: const TextStyle(fontSize: 11))
                                        : null,
                                  ),
                                ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _cartaoAgendamento(
      BuildContext context,
      QueryDocumentSnapshot<Map<String, dynamic>> doc, {
        bool mostrarRemarcar = true,
      }) {
    final dados = doc.data();
    final status = dados['status'] as String? ?? '';
    final dataHora = dados['dataHora'];
    final dataPassada = dataHora is Timestamp && dataHora.toDate().isBefore(DateTime.now());
    final cancelado = status == 'cancelado';
    final concluido = status == 'confirmado' && dataPassada;
    final cor = cancelado ? Colors.red : concluido ? Colors.green : status == 'confirmado' ? Colors.green : Colors.orange;
    final rotulo = cancelado ? 'Cancelado' : concluido ? 'Concluído' : status == 'aguardando_pagamento' ? 'Aguardando pagamento' : 'Confirmado';
    final valorTotal = (dados['valorTotal'] as num?)?.toDouble();

    return Card(
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(cancelado ? Icons.event_busy : concluido ? Icons.check_circle : Icons.event, color: cor),
              title: Text(dados['servico'] as String? ?? 'Serviço', style: const TextStyle(fontWeight: FontWeight.bold, color: bordo)),
              subtitle: Text(dataHora is Timestamp ? fmt(dataHora.toDate()) : 'Data não informada'),
              trailing: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(rotulo, style: TextStyle(color: cor, fontSize: 11, fontWeight: FontWeight.w600)),
                  if (valorTotal != null) Text(brl(valorTotal), style: const TextStyle(fontSize: 11)),
                ],
              ),
            ),
            if (cancelado && (dados['motivoCancelamento'] as String? ?? '').isNotEmpty)
              Text('Motivo: ${dados['motivoCancelamento']}', style: const TextStyle(color: Colors.red)),
            if (status == 'aguardando_pagamento')
              SizedBox(width: double.infinity, child: FilledButton.icon(
                onPressed: () => _continuarPagamento(context, doc),
                icon: const Icon(Icons.pix), label: const Text('Continuar pagamento do sinal'),
              )),
            if (mostrarRemarcar && status == 'confirmado' && !dataPassada)
              SizedBox(width: double.infinity, child: OutlinedButton.icon(
                onPressed: () => _solicitar(context, doc),
                icon: const Icon(Icons.event_repeat),
                label: const Text('Solicitar remarcação'),
                style: OutlinedButton.styleFrom(foregroundColor: bordo),
              )),
          ],
        ),
      ),
    );
  }
}


// ---------- Financeiro administrativo ----------
class AdminFinancePage extends StatefulWidget {
  const AdminFinancePage({super.key});
  @override
  State<AdminFinancePage> createState() => _AdminFinancePageState();
}

class _AdminFinancePageState extends State<AdminFinancePage> {
  static const bordo = Color(0xFF49000E);

  String periodo = 'mes';
  DateTimeRange? periodoPersonalizado;

  DateTime get inicio {
    final agora = DateTime.now();
    if (periodo == 'personalizado' && periodoPersonalizado != null) {
      return DateTime(periodoPersonalizado!.start.year, periodoPersonalizado!.start.month, periodoPersonalizado!.start.day);
    }
    if (periodo == 'semana') return DateTime(agora.year, agora.month, agora.day).subtract(Duration(days: agora.weekday - 1));
    if (periodo == 'hoje') return DateTime(agora.year, agora.month, agora.day);
    if (periodo == 'anterior') return DateTime(agora.year, agora.month - 1, 1);
    return DateTime(agora.year, agora.month, 1);
  }

  DateTime get fim {
    final agora = DateTime.now();
    if (periodo == 'personalizado' && periodoPersonalizado != null) {
      final d = periodoPersonalizado!.end;
      return DateTime(d.year, d.month, d.day + 1);
    }
    if (periodo == 'hoje') return inicio.add(const Duration(days: 1));
    if (periodo == 'semana') return inicio.add(const Duration(days: 7));
    if (periodo == 'anterior') return DateTime(agora.year, agora.month, 1);
    return DateTime(agora.year, agora.month + 1, 1);
  }

  Future<void> _selecionarPeriodoPersonalizado() async {
    final agora = DateTime.now();
    final escolhido = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(agora.year + 2, 12, 31),
      initialDateRange: periodoPersonalizado ?? DateTimeRange(
        start: DateTime(agora.year, agora.month, 1),
        end: DateTime(agora.year, agora.month, agora.day),
      ),
      helpText: 'Selecione o período financeiro',
      saveText: 'Aplicar',
    );
    if (escolhido != null && mounted) {
      setState(() {
        periodoPersonalizado = escolhido;
        periodo = 'personalizado';
      });
    }
  }

  String _dataCurta(DateTime data) =>
      '${data.day.toString().padLeft(2, '0')}/${data.month.toString().padLeft(2, '0')}/${data.year}';

  String _chaveAtendimento(Map<String, dynamic> dados) {
    final id = dados['agendamentoId']?.toString();
    if (id != null && id.isNotEmpty) return id;
    final data = dados['dataRecebimento'];
    final dia = data is Timestamp ? data.toDate() : DateTime(2000);
    return '${dados['cliente'] ?? ''}|${dados['servico'] ?? ''}|${dia.year}-${dia.month}-${dia.day}';
  }

  Future<void> _registrarRecebimento() async {
    final cliente = TextEditingController();
    final servico = TextEditingController();
    final valor = TextEditingController();
    final obs = TextEditingController();
    String forma = 'Pix';
    final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, setD) => AlertDialog(
      title: const Text('Registrar recebimento'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: cliente, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Nome da cliente')),
        TextField(controller: servico, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Procedimento')),
        TextField(controller: valor, keyboardType: TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Valor recebido (R\$)')),
        DropdownButtonFormField<String>(initialValue: forma, decoration: const InputDecoration(labelText: 'Forma de pagamento'), items: const ['Pix','Dinheiro','Cartão de débito','Cartão de crédito','Transferência','Outro'].map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(), onChanged:(v)=>setD(()=>forma=v??'Pix')),
        TextField(controller: obs, decoration: const InputDecoration(labelText: 'Observação (opcional)')),
      ])),
      actions: [TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')), FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Salvar recebimento'))],
    )));
    if (ok != true) return;
    final rawValor = valor.text.trim();
    final normalizado = rawValor.contains(',') ? rawValor.replaceAll('.', '').replaceAll(',', '.') : rawValor;
    final v = double.tryParse(normalizado);
    if (cliente.text.trim().isEmpty || servico.text.trim().isEmpty || v == null || v <= 0) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Informe cliente, procedimento e um valor válido.')));
      return;
    }
    try {
      await FirebaseFirestore.instance.collection('recebimentos').add({
        'cliente': cliente.text.trim(), 'servico': servico.text.trim(), 'valor': v,
        'formaPagamento': forma, 'observacao': obs.text.trim(),
        'dataRecebimento': Timestamp.now(), 'criadoPor': FirebaseAuth.instance.currentUser?.uid,
        'criadoEm': FieldValue.serverTimestamp(),
      });
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Recebimento registrado.')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Não foi possível registrar: $e')));
    }
  }

  Future<void> _registrarDespesa({bool recorrente = false}) async {
    final descricao = TextEditingController();
    final valor = TextEditingController();
    final obs = TextEditingController();
    String categoria = 'Materiais e insumos';
    String frequencia = 'mensal';
    final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx,setD)=>AlertDialog(
      title: Text(recorrente ? 'Nova despesa recorrente' : 'Registrar despesa'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: descricao, decoration: const InputDecoration(labelText: 'Descrição')),
        TextField(controller: valor, keyboardType: TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Valor (R\$)')),
        DropdownButtonFormField<String>(initialValue: categoria, decoration: const InputDecoration(labelText: 'Categoria'), items: const ['Materiais e insumos','Aluguel','Água e energia','Internet e telefone','Marketing','Manutenção','Outros'].map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(), onChanged:(v)=>setD(()=>categoria=v??categoria)),
        if (recorrente) DropdownButtonFormField<String>(initialValue: frequencia, decoration: const InputDecoration(labelText: 'Repetição'), items: const [DropdownMenuItem(value:'mensal',child:Text('Todo mês')),DropdownMenuItem(value:'semanal',child:Text('Toda semana'))], onChanged:(v)=>setD(()=>frequencia=v??'mensal')),
        TextField(controller: obs, decoration: const InputDecoration(labelText: 'Observação (opcional)')),
        if (recorrente) const Padding(padding: EdgeInsets.only(top:8), child: Text('O primeiro lançamento será criado agora. Os próximos poderão ser gerados pela aba Financeiro.', style: TextStyle(fontSize:12))),
      ])),
      actions: [TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Salvar'))],
    )));
    if (ok != true) return;
    final rawValor = valor.text.trim();
    final normalizado = rawValor.contains(',') ? rawValor.replaceAll('.', '').replaceAll(',', '.') : rawValor;
    final v = double.tryParse(normalizado);
    if (descricao.text.trim().isEmpty || v == null || v <= 0) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Informe descrição e valor válido.')));
      return;
    }
    final db = FirebaseFirestore.instance;
    try {
      final despesa = {'descricao':descricao.text.trim(),'valor':v,'categoria':categoria,'observacao':obs.text.trim(),'dataDespesa':Timestamp.now(),'recorrente':recorrente,'criadoPor':FirebaseAuth.instance.currentUser?.uid,'criadoEm':FieldValue.serverTimestamp()};
      await db.collection('despesas').add(despesa);
      if (recorrente) await db.collection('despesas_recorrentes').add({'descricao':descricao.text.trim(),'valor':v,'categoria':categoria,'observacao':obs.text.trim(),'frequencia':frequencia,'ativa':true,'ultimaGeracao':Timestamp.now(),'criadoPor':FirebaseAuth.instance.currentUser?.uid,'criadoEm':FieldValue.serverTimestamp()});
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Despesa registrada.')));
    } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Não foi possível salvar: $e'))); }
  }

  Future<void> _gerarRecorrentes() async {
    final db = FirebaseFirestore.instance;
    try {
      final snap = await db.collection('despesas_recorrentes').where('ativa', isEqualTo: true).get();
      int criadas = 0;
      final agora = DateTime.now();
      for (final d in snap.docs) {
        final dados = d.data();
        final ultima = dados['ultimaGeracao'];
        if (ultima is Timestamp) {
          final u = ultima.toDate();
          final mesmaCompetencia = dados['frequencia'] == 'semanal'
              ? agora.difference(u).inDays < 7
              : (u.year == agora.year && u.month == agora.month);
          if (mesmaCompetencia) continue;
        }
        await db.collection('despesas').add({'descricao':dados['descricao'],'valor':dados['valor'],'categoria':dados['categoria'],'observacao':dados['observacao'] ?? '', 'dataDespesa':Timestamp.now(),'recorrente':true,'recorrenciaId':d.id,'criadoPor':FirebaseAuth.instance.currentUser?.uid,'criadoEm':FieldValue.serverTimestamp()});
        await d.reference.update({'ultimaGeracao':Timestamp.now()});
        criadas++;
      }
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(criadas == 0 ? 'As despesas recorrentes já foram lançadas neste período.' : '$criadas despesa(s) recorrente(s) gerada(s).')));
    } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erro ao gerar despesas: $e'))); }
  }

  Widget _cardIndicador(String titulo, String valor, IconData icone, Color cor) {
    return Card(
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: bordo.withValues(alpha: 0.08)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(children: [
              Icon(icone, color: cor, size: 19),
              const SizedBox(width: 6),
              Expanded(child: Text(titulo, style: const TextStyle(fontSize: 12, color: Colors.black54))),
            ]),
            const SizedBox(height: 8),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(valor, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold, color: bordo)),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final db = FirebaseFirestore.instance;
    return StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(
      stream: db.collection('recebimentos').snapshots(),
      builder: (context, rs) => StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(
        stream: db.collection('despesas').snapshots(),
        builder: (context, ds) {
          if (rs.hasError || ds.hasError) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('Não foi possível carregar os dados financeiros. Confira as regras do Firestore.'),
              ),
            );
          }
          if (!rs.hasData || !ds.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          final todosRecebimentos = rs.data!.docs;
          final todasDespesas = ds.data!.docs;
          final recebimentos = todosRecebimentos.where((d) {
            final x = d.data()['dataRecebimento'];
            return x is Timestamp && !x.toDate().isBefore(inicio) && x.toDate().isBefore(fim);
          }).toList();
          final despesas = todasDespesas.where((d) {
            final x = d.data()['dataDespesa'];
            return x is Timestamp && !x.toDate().isBefore(inicio) && x.toDate().isBefore(fim);
          }).toList();

          final entradas = recebimentos.fold<double>(
            0, (total, d) => total + ((d.data()['valor'] as num?)?.toDouble() ?? 0),
          );
          final saidas = despesas.fold<double>(
            0, (total, d) => total + ((d.data()['valor'] as num?)?.toDouble() ?? 0),
          );

          final atendimentos = <String>{};
          final porProcedimento = <String, double>{};
          for (final doc in recebimentos) {
            final dados = doc.data();
            atendimentos.add(_chaveAtendimento(dados));
            final nome = (dados['servico'] ?? 'Não informado').toString();
            porProcedimento[nome] = (porProcedimento[nome] ?? 0) +
                ((dados['valor'] as num?)?.toDouble() ?? 0);
          }
          final quantidadeAtendimentos = atendimentos.length;
          final media = quantidadeAtendimentos == 0 ? 0.0 : entradas / quantidadeAtendimentos;
          final procedimentosOrdenados = porProcedimento.entries.toList()
            ..sort((a, b) => b.value.compareTo(a.value));

          // O gráfico sempre compara os seis meses mais recentes, independentemente do filtro.
          final agora = DateTime.now();
          final dadosMensais = <Map<String, dynamic>>[];
          for (int i = 5; i >= 0; i--) {
            final mes = DateTime(agora.year, agora.month - i, 1);
            final proximoMes = DateTime(mes.year, mes.month + 1, 1);
            final totalEntradas = todosRecebimentos.where((d) {
              final x = d.data()['dataRecebimento'];
              return x is Timestamp && !x.toDate().isBefore(mes) && x.toDate().isBefore(proximoMes);
            }).fold<double>(0, (t, d) => t + ((d.data()['valor'] as num?)?.toDouble() ?? 0));
            final totalDespesas = todasDespesas.where((d) {
              final x = d.data()['dataDespesa'];
              return x is Timestamp && !x.toDate().isBefore(mes) && x.toDate().isBefore(proximoMes);
            }).fold<double>(0, (t, d) => t + ((d.data()['valor'] as num?)?.toDouble() ?? 0));
            const nomesMeses = ['Jan','Fev','Mar','Abr','Mai','Jun','Jul','Ago','Set','Out','Nov','Dez'];
            dadosMensais.add({
              'mes': nomesMeses[mes.month - 1],
              'entradas': totalEntradas,
              'despesas': totalDespesas,
            });
          }

          // Séries adicionais para os gráficos diário e semanal.
          double somarRecebimentos(DateTime de, DateTime ate) {
            return todosRecebimentos.where((d) {
              final x = d.data()['dataRecebimento'];
              return x is Timestamp && !x.toDate().isBefore(de) && x.toDate().isBefore(ate);
            }).fold<double>(0, (t, d) => t + ((d.data()['valor'] as num?)?.toDouble() ?? 0));
          }

          final dadosDiarios = <Map<String, dynamic>>[];
          for (int i = 6; i >= 0; i--) {
            final dia = DateTime(agora.year, agora.month, agora.day).subtract(Duration(days: i));
            final proximo = dia.add(const Duration(days: 1));
            dadosDiarios.add({
              'rotulo': ['Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb', 'Dom'][dia.weekday - 1],
              'valor': somarRecebimentos(dia, proximo),
            });
          }

          final dadosSemanais = <Map<String, dynamic>>[];
          final inicioSemanaAtual = DateTime(agora.year, agora.month, agora.day)
              .subtract(Duration(days: agora.weekday - 1));
          for (int i = 3; i >= 0; i--) {
            final semana = inicioSemanaAtual.subtract(Duration(days: 7 * i));
            final proxima = semana.add(const Duration(days: 7));
            dadosSemanais.add({
              'rotulo': 'Sem ${4 - i}',
              'valor': somarRecebimentos(semana, proxima),
            });
          }

          final porFormaPagamento = <String, double>{};
          for (final doc in recebimentos) {
            final dados = doc.data();
            final forma = (dados['formaPagamento'] ?? 'Não informado').toString();
            porFormaPagamento[forma] = (porFormaPagamento[forma] ?? 0) +
                ((dados['valor'] as num?)?.toDouble() ?? 0);
          }
          final formasOrdenadas = porFormaPagamento.entries.toList()
            ..sort((a, b) => b.value.compareTo(a.value));

          final lucroLiquido = entradas - saidas;
          final margemLucro = entradas <= 0 ? 0.0 : (lucroLiquido / entradas * 100);

          final itensMovimentacao = <Map<String, dynamic>>[];
          for (final doc in recebimentos) {
            final x = doc.data();
            final data = (x['dataRecebimento'] as Timestamp).toDate();
            itensMovimentacao.add({
              'data': data,
              'widget': Card(
                elevation: 0,
                color: Colors.white,
                child: ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: Color(0xFFE5F3E9),
                    child: Icon(Icons.arrow_downward, color: Colors.green),
                  ),
                  title: Text((x['cliente'] ?? 'Cliente').toString()),
                  subtitle: Text('${x['servico'] ?? 'Procedimento'} • ${x['formaPagamento'] ?? 'Pagamento'}\n${_dataCurta(data)}'),
                  isThreeLine: true,
                  trailing: Text(
                    '+ ${brl((x['valor'] as num?)?.toDouble() ?? 0)}',
                    style: const TextStyle(color: Colors.green, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            });
          }
          for (final doc in despesas) {
            final x = doc.data();
            final data = (x['dataDespesa'] as Timestamp).toDate();
            itensMovimentacao.add({
              'data': data,
              'widget': Card(
                elevation: 0,
                color: Colors.white,
                child: ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: Color(0xFFF8E8E8),
                    child: Icon(Icons.arrow_upward, color: Colors.red),
                  ),
                  title: Text((x['descricao'] ?? 'Despesa').toString()),
                  subtitle: Text('${x['categoria'] ?? 'Outros'} • ${_dataCurta(data)}'),
                  trailing: Text(
                    '- ${brl((x['valor'] as num?)?.toDouble() ?? 0)}',
                    style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            });
          }
          itensMovimentacao.sort((a, b) => (b['data'] as DateTime).compareTo(a['data'] as DateTime));

          String nomePeriodo = periodo == 'hoje'
              ? 'Hoje'
              : periodo == 'semana'
              ? 'Esta semana'
              : periodo == 'anterior'
              ? 'Mês anterior'
              : periodo == 'personalizado'
              ? 'Período personalizado'
              : 'Este mês';

          return ListView(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text('Financeiro', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: bordo)),
                  ),
                  DropdownButton<String>(
                    value: periodo,
                    underline: const SizedBox(),
                    items: const [
                      DropdownMenuItem(value: 'hoje', child: Text('Hoje')),
                      DropdownMenuItem(value: 'semana', child: Text('Semana')),
                      DropdownMenuItem(value: 'mes', child: Text('Este mês')),
                      DropdownMenuItem(value: 'anterior', child: Text('Mês anterior')),
                      DropdownMenuItem(value: 'personalizado', child: Text('Personalizado')),
                    ],
                    onChanged: (v) async {
                      if (v == null) return;
                      if (v == 'personalizado') {
                        await _selecionarPeriodoPersonalizado();
                      } else {
                        setState(() => periodo = v);
                      }
                    },
                  ),
                ],
              ),
              if (periodo == 'personalizado' && periodoPersonalizado != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    '${_dataCurta(inicio)} até ${_dataCurta(fim.subtract(const Duration(days: 1)))}',
                    style: const TextStyle(color: Colors.black54, fontSize: 12),
                  ),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(nomePeriodo, style: const TextStyle(color: Colors.black54, fontSize: 13)),
              ),
              const SizedBox(height: 10),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 1.85,
                children: [
                  _cardIndicador('Saldo do período', brl(entradas - saidas), Icons.account_balance_wallet_outlined, bordo),
                  _cardIndicador('Entradas', brl(entradas), Icons.trending_up, Colors.green),
                  _cardIndicador('Despesas', brl(saidas), Icons.trending_down, Colors.red),
                  _cardIndicador('Atendimentos', quantidadeAtendimentos.toString(), Icons.people_outline, const Color(0xFF9A6B50)),
                ],
              ),
              const SizedBox(height: 8),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 1.85,
                children: [
                  _cardIndicador('Lucro líquido', brl(lucroLiquido), Icons.savings_outlined, lucroLiquido >= 0 ? Colors.green : Colors.red),
                  _cardIndicador('Margem de lucro', '${margemLucro.toStringAsFixed(1).replaceAll('.', ',')}%', Icons.pie_chart_outline, bordo),
                ],
              ),
              const SizedBox(height: 18),
              StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: db.collection('agendamentos').where('status', isEqualTo: 'aguardando_pagamento').snapshots(),
                builder: (context, pendentesSnapshot) {
                  final pendentes = pendentesSnapshot.data?.docs ?? [];
                  final valorPendente = pendentes.fold<double>(0, (total, doc) {
                    final dados = doc.data();
                    return total + ((dados['valorSinal'] as num?)?.toDouble() ?? 0);
                  });
                  return Card(
                    elevation: 0,
                    color: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    child: ListTile(
                      leading: const CircleAvatar(backgroundColor: Color(0xFFFFF1DA), child: Icon(Icons.schedule, color: Color(0xFF9A6B00))),
                      title: const Text('Pagamentos pendentes', style: TextStyle(fontWeight: FontWeight.w600, color: bordo)),
                      subtitle: Text('${pendentes.length} agendamento(s) aguardando pagamento do sinal'),
                      trailing: Text(brl(valorPendente), style: const TextStyle(fontWeight: FontWeight.bold, color: bordo)),
                    ),
                  );
                },
              ),
              const SizedBox(height: 18),
              Card(
                elevation: 0,
                color: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Entradas x despesas', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: bordo)),
                      const SizedBox(height: 3),
                      const Text('Comparativo dos últimos seis meses', style: TextStyle(fontSize: 12, color: Colors.black54)),
                      const SizedBox(height: 14),
                      SizedBox(
                        height: 190,
                        width: double.infinity,
                        child: CustomPaint(painter: _GraficoFinanceiroPainter(dadosMensais)),
                      ),
                      const SizedBox(height: 8),
                      const Wrap(
                        spacing: 18,
                        runSpacing: 6,
                        children: [
                          _LegendaFinanceiro(cor: Colors.green, texto: 'Entradas'),
                          _LegendaFinanceiro(cor: Color(0xFFB5527A), texto: 'Despesas'),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 1.12,
                children: [
                  _CartaoGraficoBarras(titulo: 'Faturamento diário', subtitulo: 'Últimos 7 dias', dados: dadosDiarios, cor: const Color(0xFFB5527A)),
                  _CartaoGraficoBarras(titulo: 'Faturamento semanal', subtitulo: 'Últimas 4 semanas', dados: dadosSemanais, cor: bordo),
                ],
              ),
              const SizedBox(height: 12),
              Card(
                elevation: 0,
                color: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Formas de pagamento', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: bordo)),
                      const SizedBox(height: 4),
                      const Text('Distribuição dos recebimentos no período selecionado', style: TextStyle(fontSize: 12, color: Colors.black54)),
                      const SizedBox(height: 12),
                      if (formasOrdenadas.isEmpty)
                        const Padding(padding: EdgeInsets.all(18), child: Text('Ainda não há recebimentos neste período.', textAlign: TextAlign.center))
                      else
                        Row(
                          children: [
                            SizedBox(width: 132, height: 132, child: CustomPaint(painter: _GraficoRoscaFinanceiroPainter(formasOrdenadas.map((e) => e.value).toList()))),
                            const SizedBox(width: 14),
                            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: formasOrdenadas.take(6).map((item) {
                              final indice = formasOrdenadas.indexOf(item);
                              final cores = _GraficoRoscaFinanceiroPainter.cores;
                              return Padding(padding: const EdgeInsets.only(bottom: 7), child: Row(children: [
                                Container(width: 9, height: 9, decoration: BoxDecoration(color: cores[indice % cores.length], shape: BoxShape.circle)),
                                const SizedBox(width: 6),
                                Expanded(child: Text(item.key, style: const TextStyle(fontSize: 11), overflow: TextOverflow.ellipsis)),
                                Text(brl(item.value), style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600)),
                              ]));
                            }).toList())),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                elevation: 0,
                color: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Desempenho', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: bordo)),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Expanded(child: Text('Média recebida por atendimento', style: TextStyle(color: Colors.black54))),
                          Text(brl(media), style: const TextStyle(fontWeight: FontWeight.bold, color: bordo)),
                        ],
                      ),
                      const Divider(height: 22),
                      const Text('Faturamento por procedimento', style: TextStyle(fontWeight: FontWeight.w600, color: bordo)),
                      const SizedBox(height: 8),
                      if (procedimentosOrdenados.isEmpty)
                        const Text('Ainda não há recebimentos neste período.', style: TextStyle(color: Colors.black54, fontSize: 13))
                      else
                        ...procedimentosOrdenados.take(5).map((item) {
                          final proporcao = entradas <= 0 ? 0.0 : (item.value / entradas).clamp(0.0, 1.0).toDouble();
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(child: Text(item.key, style: const TextStyle(fontSize: 13))),
                                    Text(brl(item.value), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                                  ],
                                ),
                                const SizedBox(height: 5),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(20),
                                  child: LinearProgressIndicator(
                                    value: proporcao,
                                    minHeight: 7,
                                    backgroundColor: const Color(0xFFF1E7E3),
                                    valueColor: const AlwaysStoppedAnimation<Color>(bordo),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              const Text('Ações financeiras', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: bordo)),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: OutlinedButton.icon(onPressed: _registrarRecebimento, icon: const Icon(Icons.add), label: const Text('Recebimento'))),
                  const SizedBox(width: 8),
                  Expanded(child: OutlinedButton.icon(onPressed: () => _registrarDespesa(), icon: const Icon(Icons.remove), label: const Text('Despesa'))),
                ],
              ),
              Row(
                children: [
                  Expanded(child: TextButton.icon(onPressed: () => _registrarDespesa(recorrente: true), icon: const Icon(Icons.repeat), label: const Text('Despesa recorrente'))),
                  Expanded(child: TextButton.icon(onPressed: _gerarRecorrentes, icon: const Icon(Icons.refresh), label: const Text('Gerar recorrentes'))),
                ],
              ),
              const SizedBox(height: 12),
              const Text('Histórico de movimentações', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: bordo)),
              const SizedBox(height: 6),
              if (itensMovimentacao.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('Nenhuma movimentação neste período.', textAlign: TextAlign.center, style: TextStyle(color: Colors.black54)),
                )
              else
                ...itensMovimentacao.map((item) => item['widget'] as Widget),
            ],
          );
        },
      ),
    );
  }
}

class _CartaoGraficoBarras extends StatelessWidget {
  final String titulo;
  final String subtitulo;
  final List<Map<String, dynamic>> dados;
  final Color cor;

  const _CartaoGraficoBarras({required this.titulo, required this.subtitulo, required this.dados, required this.cor});

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 12, 10, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(titulo, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF49000E))),
          Text(subtitulo, style: const TextStyle(fontSize: 10, color: Colors.black54)),
          const SizedBox(height: 12),
          Expanded(child: CustomPaint(painter: _BarrasPequenasPainter(dados, cor))),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: dados.map((d) => Expanded(child: Text(d['rotulo'].toString(), textAlign: TextAlign.center, style: const TextStyle(fontSize: 8, color: Colors.black54), maxLines: 1))).toList()),
        ]),
      ),
    );
  }
}

class _BarrasPequenasPainter extends CustomPainter {
  final List<Map<String, dynamic>> dados;
  final Color cor;
  _BarrasPequenasPainter(this.dados, this.cor);

  @override
  void paint(Canvas canvas, Size size) {
    if (dados.isEmpty || size.width <= 0 || size.height <= 0) return;
    final maximo = dados.fold<double>(0, (m, d) => math.max(m, (d['valor'] as num).toDouble()).toDouble());
    final escala = maximo <= 0 ? 1.0 : maximo;
    final largura = size.width / dados.length;
    final tinta = Paint()..color = cor;
    final grade = Paint()..color = const Color(0xFFEDE5E1)..strokeWidth = 1;
    canvas.drawLine(Offset(0, size.height - 1), Offset(size.width, size.height - 1), grade);
    for (int i = 0; i < dados.length; i++) {
      final valor = (dados[i]['valor'] as num).toDouble();
      final altura = (size.height - 5) * valor / escala;
      final rect = Rect.fromLTWH(largura * i + largura * .22, size.height - altura, largura * .56, altura);
      canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(4)), tinta);
    }
  }

  @override
  bool shouldRepaint(covariant _BarrasPequenasPainter oldDelegate) => oldDelegate.dados != dados || oldDelegate.cor != cor;
}

class _GraficoRoscaFinanceiroPainter extends CustomPainter {
  final List<double> valores;
  _GraficoRoscaFinanceiroPainter(this.valores);
  static const cores = [Color(0xFF49000E), Color(0xFFB5527A), Color(0xFFD8B7A6), Color(0xFF9A6B50), Color(0xFF6E8B83), Color(0xFFB9A0A5)];

  @override
  void paint(Canvas canvas, Size size) {
    final total = valores.fold<double>(0, (a, b) => a + b);
    if (total <= 0 || size.isEmpty) return;
    final lado = math.min(size.width, size.height);
    final rect = Rect.fromCenter(center: Offset(size.width / 2, size.height / 2), width: lado * .9, height: lado * .9);
    final tinta = Paint()..style = PaintingStyle.stroke..strokeWidth = lado * .22..strokeCap = StrokeCap.butt;
    var inicio = -math.pi / 2;
    for (int i = 0; i < valores.length; i++) {
      final varredura = valores[i] / total * math.pi * 2;
      tinta.color = cores[i % cores.length];
      canvas.drawArc(rect, inicio, varredura, false, tinta);
      inicio += varredura;
    }
    final texto = TextPainter(text: TextSpan(text: '100%', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF49000E))), textDirection: TextDirection.ltr)..layout();
    texto.paint(canvas, Offset((size.width - texto.width) / 2, (size.height - texto.height) / 2));
  }

  @override
  bool shouldRepaint(covariant _GraficoRoscaFinanceiroPainter oldDelegate) => oldDelegate.valores != valores;
}

class _LegendaFinanceiro extends StatelessWidget {
  final Color cor;
  final String texto;
  const _LegendaFinanceiro({required this.cor, required this.texto});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(color: cor, borderRadius: BorderRadius.circular(3))),
        const SizedBox(width: 6),
        Text(texto, style: const TextStyle(fontSize: 12, color: Colors.black54)),
      ],
    );
  }
}

class _GraficoFinanceiroPainter extends CustomPainter {
  final List<Map<String, dynamic>> dados;
  _GraficoFinanceiroPainter(this.dados);

  @override
  void paint(Canvas canvas, Size size) {
    if (dados.isEmpty || size.width <= 0 || size.height <= 0) return;

    const margemEsquerda = 8.0;
    const margemDireita = 8.0;
    const margemTopo = 10.0;
    const margemBase = 28.0;
    final areaAltura = size.height - margemTopo - margemBase;
    final areaLargura = size.width - margemEsquerda - margemDireita;
    final maximo = dados.fold<double>(0, (m, d) {
      final a = (d['entradas'] as num).toDouble();
      final b = (d['despesas'] as num).toDouble();
      return math.max(m, math.max(a, b)).toDouble();
    });
    final escala = maximo <= 0 ? 1.0 : maximo * 1.15;

    final grade = Paint()
      ..color = const Color(0xFFEDE5E1)
      ..strokeWidth = 1;
    for (int i = 0; i <= 3; i++) {
      final y = margemTopo + areaAltura * i / 3;
      canvas.drawLine(Offset(margemEsquerda, y), Offset(size.width - margemDireita, y), grade);
    }

    final larguraGrupo = areaLargura / dados.length;
    final larguraBarra = math.min(15.0, larguraGrupo * 0.28);
    final tintaEntrada = Paint()..color = Colors.green;
    final tintaDespesa = Paint()..color = const Color(0xFFB5527A);

    for (int i = 0; i < dados.length; i++) {
      final centro = margemEsquerda + larguraGrupo * (i + 0.5);
      final entrada = (dados[i]['entradas'] as num).toDouble();
      final despesa = (dados[i]['despesas'] as num).toDouble();
      final alturaEntrada = areaAltura * entrada / escala;
      final alturaDespesa = areaAltura * despesa / escala;
      final rectEntrada = Rect.fromLTWH(
        centro - larguraBarra - 2,
        margemTopo + areaAltura - alturaEntrada,
        larguraBarra,
        alturaEntrada,
      );
      final rectDespesa = Rect.fromLTWH(
        centro + 2,
        margemTopo + areaAltura - alturaDespesa,
        larguraBarra,
        alturaDespesa,
      );
      canvas.drawRRect(RRect.fromRectAndRadius(rectEntrada, const Radius.circular(4)), tintaEntrada);
      canvas.drawRRect(RRect.fromRectAndRadius(rectDespesa, const Radius.circular(4)), tintaDespesa);

      final texto = TextPainter(
        text: TextSpan(
          text: dados[i]['mes'].toString(),
          style: const TextStyle(fontSize: 10, color: Colors.black54),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      texto.paint(canvas, Offset(centro - texto.width / 2, size.height - 18));
    }
  }

  @override
  bool shouldRepaint(covariant _GraficoFinanceiroPainter oldDelegate) => oldDelegate.dados != dados;
})
        .hasMatch(valor);
  }

  Future<void> enviarRecuperacao() async {
    final emailDigitado = emailController.text.trim();

    if (!emailValido(emailDigitado)) {
      setState(() {
        erro = 'Informe um endereço de e-mail válido.';
        enviado = false;
      });
      return;
    }

    setState(() {
      carregando = true;
      erro = null;
      enviado = false;
    });

    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(
        email: emailDigitado,
      );

      if (!mounted) return;

      setState(() {
        enviado = true;
      });
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;

      setState(() {
        if (e.code == 'invalid-email') {
          erro = 'O endereço de e-mail é inválido.';
        } else if (e.code == 'too-many-requests') {
          erro = 'Muitas tentativas. Aguarde um pouco e tente novamente.';
        } else if (e.code == 'network-request-failed') {
          erro = 'Verifique sua conexão com a internet.';
        } else {
          erro = 'Não foi possível enviar o e-mail. Tente novamente.';
        }
      });
    } catch (_) {
      if (!mounted) return;

      setState(() {
        erro = 'Ocorreu um erro inesperado. Tente novamente.';
      });
    } finally {
      if (mounted) {
        setState(() => carregando = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFAF5F1),
      appBar: AppBar(
        backgroundColor: const Color(0xFFFAF5F1),
        foregroundColor: corBordo,
        elevation: 0,
        title: const Text('Recuperar senha'),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Image.asset(
                    'assets/logo_login.png',
                    width: 112,
                    height: 112,
                  ),
                  const SizedBox(height: 24),
                  const Text(
                    'Esqueceu sua senha?',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      color: corBordo,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Informe o e-mail cadastrado. '
                    'Enviaremos as instruções para criar uma nova senha.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 28),
                  TextField(
                    controller: emailController,
                    keyboardType: TextInputType.emailAddress,
                    autocorrect: false,
                    enabled: !carregando,
                    decoration: const InputDecoration(
                      prefixIcon: Icon(
                        Icons.email_outlined,
                        color: corBordo,
                      ),
                      labelText: 'E-mail cadastrado',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (erro != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      erro!,
                      style: const TextStyle(
                        color: Colors.red,
                        fontSize: 13,
                      ),
                    ),
                  ],
                  if (enviado) ...[
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE8F3E8),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.check_circle_outline,
                            color: Colors.green,
                          ),
                          SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Se houver uma conta associada a esse e-mail, '
                              'você receberá as instruções para redefinir '
                              'sua senha. Confira também a pasta de spam.',
                              style: TextStyle(
                                color: Colors.black87,
                                height: 1.4,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: carregando
                          ? null
                          : enviarRecuperacao,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: corBordo,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          vertical: 15,
                        ),
                      ),
                      child: carregando
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Text('Enviar link de recuperação'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed: carregando
                        ? null
                        : () => Navigator.pop(context),
                    style: TextButton.styleFrom(
                      foregroundColor: corBordo,
                    ),
                    child: const Text('Voltar para o login'),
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

// ---------- Home com abas ----------
class HomePage extends StatefulWidget {
  final String email;
  const HomePage({super.key, required this.email});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  // Preserva a última aba mesmo se o AuthGate reconstruir a HomePage no Web.
  static int _ultimaAbaSelecionada = 0;
  int tab = _ultimaAbaSelecionada;

  void _selecionarAba(int indice) {
    setState(() {
      tab = indice;
      _ultimaAbaSelecionada = indice;
    });
  }
  ProcedureInfo? _procedimentoSelecionado;
  StreamSubscription<String>? _assinaturaToken;

  @override
  void initState() {
    super.initState();
    _configurarNotificacoes();
  }

  Future<void> _configurarNotificacoes() async {
    final usuario = FirebaseAuth.instance.currentUser;
    if (usuario == null) return;

    try {
      final messaging = FirebaseMessaging.instance;

      // Solicita autorização para exibir notificações no aparelho.
      final permissao = await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );

      if (permissao.authorizationStatus == AuthorizationStatus.denied) {
        return;
      }

      // Salva o token atual e acompanha futuras renovações do FCM.
      // Mantemos a API de token FCM porque o servidor planejado envia para
      // registration tokens. A migração para FID exige alterar também o Worker.
      // ignore: deprecated_member_use
      final token = await messaging.getToken();
      if (token != null && token.isNotEmpty) {
        await _salvarTokenNotificacao(usuario.uid, token);
      }

      await _assinaturaToken?.cancel();
      // ignore: deprecated_member_use
      _assinaturaToken = messaging.onTokenRefresh.listen((novoToken) {
        _salvarTokenNotificacao(usuario.uid, novoToken);
      });
    } catch (e) {
      // A falha de notificações não deve impedir o uso do aplicativo.
      debugPrint('Não foi possível configurar notificações: $e');
    }
  }

  Future<void> _salvarTokenNotificacao(String uid, String token) async {
    final plataforma = defaultTargetPlatform == TargetPlatform.iOS
        ? 'ios'
        : 'android';

    await FirebaseFirestore.instance
        .collection('tokens_notificacao')
        .doc(uid)
        .set({
      'uid': uid,
      'token': token,
      'plataforma': plataforma,
      'atualizadoEm': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  // Exibe os detalhes dentro da própria HomePage. Assim, o retorno do
  // navegador (Edge/PWA) e o botão Voltar não descartam a aba selecionada.
  void _abrirDetalheProcedimento(ProcedureInfo procedimento) {
    setState(() {
      tab = 1;
      _ultimaAbaSelecionada = 1;
      _procedimentoSelecionado = procedimento;
    });
  }

  void _fecharDetalheProcedimento() {
    if (!mounted || _procedimentoSelecionado == null) return;
    setState(() {
      _procedimentoSelecionado = null;
      tab = 1;
      _ultimaAbaSelecionada = 1;
    });
  }

  @override
  void dispose() {
    _assinaturaToken?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      ProfilePage(onAgendar: () => _selecionarAba(2)),
      ProceduresPage(onOpenDetail: _abrirDetalheProcedimento),
      BookPage(onBooked: () => _selecionarAba(3)),
      const MyBookingsPage(),
    ];
    return PopScope<void>(
      canPop: _procedimentoSelecionado == null,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _procedimentoSelecionado != null) {
          _fecharDetalheProcedimento();
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFFFAF5F1),
        appBar: _procedimentoSelecionado == null ? AppBar(
          backgroundColor: const Color(0xFFFAF5F1),
          foregroundColor: const Color(0xFF49000E),
          title: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: FirebaseAuth.instance.currentUser == null
                ? null
                : FirebaseFirestore.instance
                .collection('clientes')
                .doc(FirebaseAuth.instance.currentUser!.uid)
                .snapshots(),
            builder: (context, snapshot) {
              final nomeCompleto = snapshot.data?.data()?['nome'] as String? ?? '';
              final primeiroNome = nomeCompleto.trim().isEmpty
                  ? ''
                  : nomeCompleto.trim().split(RegExp(r'\s+')).first;
              final hora = DateTime.now().hour;
              final saudacao = hora < 12
                  ? 'Bom dia'
                  : hora < 18
                  ? 'Boa tarde'
                  : 'Boa noite';
              return Text(
                primeiroNome.isEmpty ? saudacao : '$saudacao, $primeiroNome!',
                style: const TextStyle(fontWeight: FontWeight.bold),
              );
            },
          ),
          actions: [
            IconButton(
              icon: const Icon(Icons.logout),
              onPressed: () async {
                await FirebaseAuth.instance.signOut();
                if (!context.mounted) return;
                Navigator.pushAndRemoveUntil(
                  context,
                  MaterialPageRoute(builder: (_) => const LoginPage()),
                      (route) => false,
                );
              },
            ),
          ],
        ) : null,
        body: _procedimentoSelecionado == null
            ? pages[tab]
            : ProcedureDetailPage(
          procedimento: _procedimentoSelecionado!,
          onBack: _fecharDetalheProcedimento,
        ),
        bottomNavigationBar: _procedimentoSelecionado == null ? NavigationBar(
          backgroundColor: const Color(0xFFFAF5F1),
          indicatorColor: const Color(0xFFD8B7A6),
          selectedIndex: tab,
          onDestinationSelected: _selecionarAba,
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined, color: Color(0xFF49000E)),
              label: 'Início',
            ),
            NavigationDestination(
              icon: Icon(Icons.auto_awesome_outlined, color: Color(0xFF49000E)),
              label: 'Procedimentos',
            ),
            NavigationDestination(
              icon: Icon(Icons.event_available, color: Color(0xFF49000E)),
              label: 'Agendar',
            ),
            NavigationDestination(
              icon: Icon(Icons.list_alt, color: Color(0xFF49000E)),
              label: 'Meus horários',
            ),
          ],
        ) : null,
      ),
    );
  }
}



// ---------- Guia de procedimentos para a cliente ----------
class ProceduresPage extends StatelessWidget {
  const ProceduresPage({super.key, required this.onOpenDetail});

  final ValueChanged<ProcedureInfo> onOpenDetail;

  static const bordo = Color(0xFF49000E);
  static const fundo = Color(0xFFFAF5F1);

  static const List<ProcedureInfo> procedimentos = [
    ProcedureInfo(
      titulo: 'Design Personalizado',
      resumo: 'Design de sobrancelhas pensado para valorizar seus traços e sua beleza natural.',
      imagem: 'assets/design_personalizado.jpeg',
      imagemAntesDepois: 'assets/ad_design_personalizado.jpeg',
      icone: Icons.auto_awesome_outlined,
      sobre:
      'O design personalizado considera o formato do rosto, as características naturais das sobrancelhas e o resultado desejado. O desenho é planejado individualmente para valorizar a harmonia facial, respeitando o formato e a expressão de cada pessoa.',
      indicado:
      'Pode ser indicado para quem deseja organizar, definir ou harmonizar o formato das sobrancelhas sem recorrer à micropigmentação. O desenho é ajustado conforme a avaliação individual.',
      cuidadosAntes: [
        'Se possível, evite retirar os pelos da região antes da avaliação para permitir observar o formato natural.',
        'Informe se possui alergias ou sensibilidade a cosméticos utilizados na região.',
        'Avise a profissional sobre irritações, feridas ou alterações na pele das sobrancelhas.',
      ],
      cuidadosDepois: [
        'Evite esfregar a região logo após o procedimento.',
        'Siga as orientações recebidas para higienizar e cuidar da pele.',
        'Caso surja irritação persistente ou reação inesperada, procure orientação profissional.',
      ],
      cicatrizacao:
      'O design não é um procedimento de implantação de pigmento. A pele pode apresentar sensibilidade passageira, dependendo dos produtos e técnicas utilizados.',
      alertas:
      'Informe previamente sobre alergias, sensibilidades ou condições de pele. Se houver irritação intensa ou persistente, procure orientação de saúde.',
    ),
    ProcedureInfo(
      titulo: 'Design Personalizado com Henna',
      resumo: 'Design de sobrancelhas com aplicação de henna para realçar e preencher visualmente.',
      imagem: 'assets/design_personalizado_henna.jpeg',
      icone: Icons.brush_outlined,
      sobre:
      'O design personalizado com henna combina o mapeamento das sobrancelhas com a aplicação de henna para criar um efeito de preenchimento e realce temporário. A tonalidade e o desenho são escolhidos considerando os traços e a preferência de cada pessoa.',
      indicado:
      'Pode ser uma opção para quem deseja visualizar as sobrancelhas mais definidas e preenchidas por um período temporário. A intensidade e a duração do efeito variam conforme a pele, os cuidados e o produto utilizado.',
      cuidadosAntes: [
        'Informe se já teve alergia ou reação a henna, tinturas ou cosméticos.',
        'Avise a profissional sobre sensibilidades, irritações ou lesões na região.',
        'Siga as orientações recebidas antes da aplicação e não utilize produtos na região sem recomendação.',
      ],
      cuidadosDepois: [
        'Evite esfregar ou lavar excessivamente a região logo após a aplicação, conforme orientação profissional.',
        'Evite produtos oleosos ou esfoliantes diretamente nas sobrancelhas para não acelerar a remoção do efeito.',
        'Não reaplique o produto se houver coceira, vermelhidão ou irritação.',
      ],
      cicatrizacao:
      'A henna colore temporariamente os pelos e pode deixar uma marca superficial na pele. A intensidade diminui gradualmente com a renovação natural da pele e a higienização.',
      alertas:
      'A henna pode causar reações alérgicas. Informe qualquer histórico de alergia e interrompa o uso se houver coceira, ardência, inchaço ou vermelhidão. Reações importantes precisam de avaliação de saúde.',
    ),
    ProcedureInfo(
      titulo: 'Brow Lamination',
      resumo: 'Alinhamento e realce dos fios das sobrancelhas, com duas opções de acabamento.',
      imagem: 'assets/brow_lamination.jpeg',
      icone: Icons.auto_awesome,
      sobre: 'Brow Lamination é um procedimento estético que trabalha o alinhamento e a direção dos fios das sobrancelhas, criando uma aparência mais organizada e volumosa. O resultado e a indicação dependem da avaliação dos fios e da pele.',
      indicado: 'Pode ser uma opção para quem deseja alinhar os fios e obter uma aparência mais preenchida. A profissional deve avaliar a região e a condição dos fios antes da realização.',
      cuidadosAntes: [
        'Informe se possui alergias ou sensibilidade a cosméticos e produtos utilizados na região.',
        'Avise a profissional sobre irritações, feridas ou alterações na pele das sobrancelhas.',
        'Informe se realizou recentemente outro procedimento na região.',
      ],
      cuidadosDepois: [
        'Siga as orientações específicas da profissional sobre higienização e cuidados com os fios.',
        'Evite esfregar ou manipular excessivamente as sobrancelhas logo após o procedimento.',
        'Suspenda o uso de produtos que causem irritação e procure orientação se houver reação.',
      ],
      cicatrizacao: 'Não é um procedimento de implantação de pigmento. Pode ocorrer sensibilidade passageira, e a aparência dos fios muda gradualmente conforme os cuidados e o crescimento natural.',
      alertas: 'Os produtos utilizados podem causar irritação ou reação alérgica. Informe seu histórico de alergias e procure orientação de saúde se houver inchaço importante, ardência intensa ou sintomas persistentes.',
      variacoes: [
        ProcedureInfo(
          titulo: 'Brow + Henna',
          resumo: 'Brow Lamination com realce temporário da cor por meio da henna.',
          imagem: '',
          icone: Icons.brush_outlined,
          sobre: 'Esta opção combina o alinhamento dos fios do Brow Lamination com a aplicação de henna para acrescentar cor e criar uma aparência visualmente mais preenchida. O desenho e a tonalidade são definidos conforme a avaliação e a preferência da cliente.',
          indicado: 'Pode ser indicada para quem deseja alinhar os fios e acrescentar um efeito de preenchimento e definição temporária com henna.',
          cuidadosAntes: [
            'Informe se já teve alergia ou reação a henna, tinturas ou cosméticos.',
            'Avise a profissional sobre sensibilidades, irritações ou lesões na região.',
            'Informe se realizou recentemente outro procedimento nas sobrancelhas.',
          ],
          cuidadosDepois: [
            'Evite esfregar ou lavar excessivamente a região logo após a aplicação, conforme orientação profissional.',
            'Evite produtos oleosos ou esfoliantes diretamente nas sobrancelhas enquanto desejar preservar o efeito da henna.',
            'Não reaplique produtos se houver coceira, vermelhidão ou irritação.',
          ],
          cicatrizacao: 'A henna proporciona coloração temporária aos pelos e pode deixar uma marca superficial na pele. A intensidade diminui gradualmente com a renovação natural da pele e a higienização.',
          alertas: 'A henna e os demais cosméticos podem causar reações alérgicas. Informe qualquer histórico de alergia e procure orientação se houver coceira, ardência, inchaço ou vermelhidão persistente.',
        ),
        ProcedureInfo(
          titulo: 'Brow + Coloração',
          resumo: 'Brow Lamination com coloração dos fios para realçar a tonalidade.',
          imagem: '',
          icone: Icons.color_lens_outlined,
          sobre: 'Esta opção combina o alinhamento dos fios do Brow Lamination com a aplicação de coloração específica para sobrancelhas. A cor é escolhida para harmonizar com os fios e o resultado desejado.',
          indicado: 'Pode ser uma opção para quem deseja alinhar os fios e realçar ou uniformizar visualmente sua tonalidade. A escolha do produto e da cor depende da avaliação profissional.',
          cuidadosAntes: [
            'Informe se já teve alergia ou reação a tinturas, colorações ou cosméticos.',
            'Avise a profissional sobre sensibilidades, irritações ou lesões na região.',
            'Siga as orientações sobre teste de sensibilidade e preparo indicadas para o produto utilizado.',
          ],
          cuidadosDepois: [
            'Evite esfregar ou lavar excessivamente a região logo após o procedimento, conforme orientação profissional.',
            'Utilize somente produtos de cuidado indicados para a região.',
            'Não reaplique a coloração se houver coceira, ardência, vermelhidão ou irritação.',
          ],
          cicatrizacao: 'A coloração realça temporariamente os fios e sua intensidade diminui gradualmente. A duração varia conforme o produto, os fios e os cuidados realizados.',
          alertas: 'Produtos de coloração podem provocar reações alérgicas. Utilize apenas produtos apropriados para sobrancelhas, seguindo as instruções do fabricante e da profissional. Reações importantes ou persistentes precisam de avaliação de saúde.',
        ),
      ],
    ),
    ProcedureInfo(
      titulo: 'Micropigmentação Nanoblading',
      resumo: 'Técnica de desenho de fios para efeito delicado nas sobrancelhas.',
      imagem: 'assets/micro_nano.png',
      imagemAntesDepois: 'assets/ad_nanoblanding.jpeg',
      icone: Icons.draw_outlined,
      sobre:
      'Nanoblading é uma técnica de micropigmentação de sobrancelhas que '
          'busca reproduzir visualmente fios delicados. O desenho, a técnica e '
          'a possibilidade de realização dependem da avaliação da pele e das características da região.',
      indicado:
      'Pode ser considerada por quem deseja um efeito de fios e maior definição. '
          'Nem todos os tipos de pele ou condições da região são adequados para a técnica.',
      cuidadosAntes: [
        'Converse sobre o resultado esperado e mostre referências realistas.',
        'Informe alergias, sensibilidades, condições de saúde e medicamentos em uso.',
        'Evite a sessão se a pele estiver irritada, lesionada ou com inflamação.',
        'Siga as recomendações individuais da profissional.',
      ],
      cuidadosDepois: [
        'Siga a rotina de limpeza indicada e mantenha a região protegida conforme orientação.',
        'Não esfregue, coce ou retire crostas.',
        'Evite maquiagem, cosméticos não autorizados e exposição solar intensa durante a recuperação.',
        'Evite piscina, sauna e suor excessivo até receber liberação da profissional.',
      ],
      cicatrizacao:
      'A definição dos fios e a intensidade do pigmento podem mudar ao longo da cicatrização. '
          'O resultado varia de pessoa para pessoa e deve ser acompanhado na revisão.',
      alertas:
      'A avaliação profissional é importante para decidir se a técnica é apropriada. '
          'Sinais como dor crescente, vermelhidão intensa, secreção ou febre exigem orientação de saúde.',
    ),

    ProcedureInfo(
      titulo: 'Micropigmentação Shadow',
      resumo: 'Efeito sombreado para sobrancelhas mais preenchidas e definidas.',
      imagem: 'assets/micro_shadow.jpeg',
      imagemAntesDepois: 'assets/ad_shadow.jpeg',
      icone: Icons.brush,
      sobre:
      'A micropigmentação Shadow cria um efeito de sombra suave nas sobrancelhas, '
          'proporcionando preenchimento, definição e destaque. A intensidade e o desenho '
          'são personalizados conforme as características da pele e o resultado desejado.',
      indicado:
      'Pode ser indicada para quem deseja sobrancelhas com aparência mais preenchida '
          'e definida, com efeito semelhante ao de uma maquiagem suave. A indicação depende '
          'da avaliação individual da profissional.',
      cuidadosAntes: [
        'Converse sobre o formato, a intensidade e o resultado esperado.',
        'Informe alergias, sensibilidades, condições de saúde e medicamentos em uso.',
        'Evite realizar o procedimento se a pele estiver irritada, lesionada ou inflamada.',
        'Siga as recomendações individuais da profissional antes da sessão.',
      ],
      cuidadosDepois: [
        'Siga a rotina de higienização e os cuidados indicados pela profissional.',
        'Não esfregue, coce ou retire possíveis crostas da região.',
        'Evite maquiagem e produtos não autorizados durante a recuperação.',
        'Evite exposição solar intensa, piscina, sauna e suor excessivo até receber liberação.',
      ],
      cicatrizacao:
      'A cor e a intensidade do sombreado podem mudar durante a cicatrização. '
          'O resultado final aparece gradualmente e varia conforme a pele e os cuidados realizados.',
      alertas:
      'A avaliação profissional é importante para verificar se a técnica é adequada. '
          'Dor crescente, vermelhidão intensa, secreção ou febre exigem orientação de saúde.',
    ),
    ProcedureInfo(
      titulo: 'Micropigmentação Shadow Line',
      resumo: 'Combinação de fios e sombreado para sobrancelhas definidas e naturais.',
      imagem: 'assets/micro_shadow_line.jpeg',
      icone: Icons.brush,
      sobre:
      'A Shadow Line combina o desenho de fios com um efeito sombreado, unindo '
          'naturalidade e preenchimento. A combinação busca criar dimensão e definição '
          'nas sobrancelhas, respeitando o formato do rosto e as características individuais.',
      indicado:
      'Pode ser considerada por quem deseja unir a aparência de fios desenhados '
          'a um preenchimento suave. A escolha da técnica e do resultado depende de avaliação individual.',
      cuidadosAntes: [
        'Converse sobre o desenho dos fios, o efeito sombreado e o resultado esperado.',
        'Informe alergias, sensibilidades, condições de saúde e medicamentos em uso.',
        'Evite realizar o procedimento se a pele estiver irritada, lesionada ou inflamada.',
        'Siga as recomendações individuais da profissional antes da sessão.',
      ],
      cuidadosDepois: [
        'Siga a rotina de higienização e os cuidados indicados pela profissional.',
        'Não esfregue, coce ou retire possíveis crostas da região.',
        'Evite maquiagem e produtos não autorizados durante a recuperação.',
        'Evite exposição solar intensa, piscina, sauna e suor excessivo até receber liberação.',
      ],
      cicatrizacao:
      'O desenho dos fios e a intensidade do sombreado podem mudar durante a cicatrização. '
          'O resultado final aparece gradualmente e varia conforme a pele e os cuidados realizados.',
      alertas:
      'A avaliação profissional é importante para verificar se a técnica é adequada. '
          'Dor crescente, vermelhidão intensa, secreção ou febre exigem orientação de saúde.',
    ),
    ProcedureInfo(
      titulo: 'Revitalização Labial',
      resumo: 'Realce da aparência natural dos lábios, com foco em viço e uniformidade.',
      imagem: 'assets/micro_revitalizacao.jpeg',
      icone: Icons.face_retouching_natural,
      sobre:
      'A revitalização labial é um procedimento estético voltado a melhorar a aparência dos lábios, valorizando seu aspecto natural. A técnica e os produtos utilizados devem ser definidos conforme avaliação individual. '
          'O cliente poderá escolher a cor que desejar.',
      indicado:
      'Pode ser considerada por quem deseja melhorar a aparência dos lábios, buscando mais viço e uniformidade. A indicação depende da avaliação profissional.',
      cuidadosAntes: [
        'Informe alergias, sensibilidades, condições de saúde e medicamentos em uso.',
        'Comunique se possui histórico de herpes labial ou reações anteriores na região.',
        'Não realize o procedimento se houver feridas, bolhas ou irritação ativa.',
        'Siga as orientações individuais da profissional antes da sessão.',
      ],
      cuidadosDepois: [
        'Siga as orientações de higienização e hidratação fornecidas pela profissional.',
        'Evite tocar, esfregar ou manipular excessivamente os lábios.',
        'Utilize somente produtos autorizados durante a recuperação.',
        'Evite exposição solar intensa e outros fatores irritantes conforme orientação.',
      ],
      cicatrizacao:
      'A recuperação depende da técnica e dos produtos utilizados. Podem ocorrer alterações temporárias na aparência e sensibilidade dos lábios.',
      alertas:
      'A avaliação profissional é indispensável para verificar a adequação do procedimento. Dor intensa, inchaço importante, bolhas ou secreção precisam de avaliação de saúde.',
    ),
    ProcedureInfo(
      titulo: 'Neutralização Labial',
      resumo: 'Técnica de micropigmentação para equilibrar visualmente a tonalidade dos lábios.',
      imagem: 'assets/micro_neutralizacao.jpeg',
      imagemAntesDepois: 'assets/ad_neutralizacao.jpeg',
      icone: Icons.palette_outlined,
      sobre:
      'A neutralização labial é uma técnica de micropigmentação que busca equilibrar visualmente tonalidades dos lábios por meio de pigmentos escolhidos conforme as características individuais. O planejamento considera a tonalidade natural e o resultado possível.',
      indicado:
      'Pode ser considerada por quem deseja suavizar diferenças de tonalidade ou equilibrar visualmente a cor dos lábios. A indicação e o planejamento dependem de avaliação individual.',
      cuidadosAntes: [
        'Informe se possui histórico de herpes labial, alergias ou reações anteriores.',
        'Comunique condições de saúde e medicamentos em uso.',
        'Não realize a sessão se houver feridas, bolhas ou irritação ativa nos lábios.',
        'Converse sobre expectativas e resultados possíveis com a profissional.',
      ],
      cuidadosDepois: [
        'Siga cuidadosamente as orientações de higienização e hidratação.',
        'Não retire crostas nem manipule a região.',
        'Evite batons e produtos não autorizados durante a recuperação.',
        'Evite sol intenso, piscina, sauna e atrito conforme orientação profissional.',
      ],
      cicatrizacao:
      'A tonalidade pode apresentar mudanças durante a cicatrização. O resultado final aparece gradualmente e pode exigir avaliação de retoque.',
      alertas:
      'A neutralização não garante uma tonalidade específica em todos os casos. Histórico de herpes, alterações na pele e outras condições devem ser avaliados antes do procedimento.',
    ),
    ProcedureInfo(
      titulo: 'Efeito batom',
      resumo: 'Realce da tonalidade e do contorno dos lábios.',
      imagem: 'assets/micro_labial.png',
      imagemAntesDepois: 'assets/ad_efeitobatom.jpeg',
      icone: Icons.face_3_outlined,
      sobre:
      'A micropigmentação labial é um procedimento estético que utiliza '
          'pigmentos para valorizar a tonalidade e a aparência dos lábios. '
          'A escolha da cor e da técnica deve considerar o tom natural, a pele e o resultado desejado. '
          'O cliente poderá escolher a cor que desejar.',
      indicado:
      'Para quem deseja dar mais cor, definição e aparência de lábios maquiados como se estivesse usando batom'
          'uniformizar visualmente a tonalidade. A avaliação individual é indispensável.',
      cuidadosAntes: [
        'Informe se já teve herpes labial, alergias, irritações ou qualquer reação anterior na região.',
        'Informe à profissional sobre medicamentos em uso e condições de saúde.',
        'Não realize a sessão se houver feridas, bolhas ou irritação ativa nos lábios.',
        'Siga as orientações específicas fornecidas antes do atendimento.',
      ],
      cuidadosDepois: [
        'Higienize e hidrate os lábios somente conforme a orientação profissional.',
        'Não puxe pelinhas nem remova crostas.',
        'Evite batons e produtos não autorizados durante a recuperação.',
        'Evite sol intenso, piscina, sauna e atrito na região enquanto cicatriza.',
      ],
      cicatrizacao:
      'É possível ocorrer sensibilidade, inchaço leve e mudança temporária na intensidade da cor. '
          'A tonalidade final aparece gradualmente, conforme a pele se recupera.',
      alertas:
      'Se você tem histórico de herpes labial, converse com a profissional antes de agendar para receber orientação adequada. '
          'Bolhas, dor importante, secreção ou piora dos sintomas precisam de avaliação de saúde.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        const Text(
          'Conheça nossos procedimentos',
          style: TextStyle(
            color: bordo,
            fontSize: 23,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Informações para você conhecer as técnicas, entender os cuidados '
              'e chegar mais preparada à sua avaliação.',
          style: TextStyle(height: 1.4),
        ),
        const SizedBox(height: 18),
        for (final procedimento in procedimentos) ...[
          if (procedimento.titulo == 'Design Personalizado')
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text(
                'Sobrancelhas',
                style: TextStyle(
                  color: bordo,
                  fontSize: 19,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          if (procedimento.titulo == 'Revitalização Labial')
            const Padding(
              padding: EdgeInsets.only(top: 10, bottom: 12),
              child: Text(
                'Lábios',
                style: TextStyle(
                  color: bordo,
                  fontSize: 19,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          if (procedimento.variacoes.isEmpty)
            Card(
              color: Colors.white,
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: Color(0xFFEDE5E1)),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => onOpenDetail(procedimento),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      height: 185,
                      width: double.infinity,
                      child: ClipRect(
                        child: Transform.scale(
                          scale: procedimento.imagem == 'assets/brow_lamination.jpeg' ? 1.35 : 1.0,
                          alignment: procedimento.imagem == 'assets/brow_lamination.jpeg'
                              ? const Alignment(0, 0.5)
                              : Alignment.topCenter,                          child: Image.asset(
                          procedimento.imagem,
                          fit: BoxFit.cover,
                          alignment:
                          (procedimento.imagem == 'assets/micro_nano.png' ||
                              procedimento.imagem == 'assets/micro_sobrancelhas.png')
                              ? const Alignment(0, -0.45)
                              : Alignment.center,
                          errorBuilder: (_, _, _) => Container(
                            color: const Color(0xFFF2E3DA),
                            child: Icon(procedimento.icone, size: 58, color: bordo),
                          ),
                        ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(15, 13, 15, 15),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  procedimento.titulo,
                                  style: const TextStyle(
                                    color: bordo,
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 5),
                                Text(procedimento.resumo,
                                    style: const TextStyle(height: 1.35)),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          const Icon(Icons.chevron_right, color: bordo),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            Card(
              color: Colors.white,
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: Color(0xFFEDE5E1)),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    height: 185,
                    width: double.infinity,
                    child: Image.asset(
                      procedimento.imagem,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Container(
                        color: const Color(0xFFF2E3DA),
                        child: Icon(procedimento.icone, size: 58, color: bordo),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(15, 13, 15, 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          procedimento.titulo,
                          style: const TextStyle(
                            color: bordo,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(procedimento.resumo,
                            style: const TextStyle(height: 1.35)),
                        const SizedBox(height: 12),
                        const Text(
                          'Escolha o acabamento:',
                          style: TextStyle(
                            color: bordo,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  for (final variacao in procedimento.variacoes)
                    ListTile(
                      contentPadding:
                      const EdgeInsets.symmetric(horizontal: 15, vertical: 2),
                      leading: Icon(variacao.icone, color: bordo),
                      title: Text(
                        variacao.titulo,
                        style: const TextStyle(
                          color: bordo,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      subtitle: Text(variacao.resumo),
                      trailing: const Icon(Icons.chevron_right, color: bordo),
                      onTap: () => onOpenDetail(variacao),
                    ),
                  const SizedBox(height: 6),
                ],
              ),
            ),
        ],
        const SizedBox(height: 4),
        const Text(
          'As informações são gerais e não substituem a avaliação individual '
              'nem as orientações passadas pela profissional.',
          style: TextStyle(
            color: Colors.black54,
            fontSize: 12,
            height: 1.4,
          ),
        ),
      ],
    );
  }
}

class ProcedureInfo {
  final String titulo;
  final String resumo;
  final String imagem;
  final String? imagemAntesDepois;
  final IconData icone;
  final String sobre;
  final String indicado;
  final List<String> cuidadosAntes;
  final List<String> cuidadosDepois;
  final String cicatrizacao;
  final String alertas;
  final List<ProcedureInfo> variacoes;

  const ProcedureInfo({
    required this.titulo,
    required this.resumo,
    required this.imagem,
    this.imagemAntesDepois,
    required this.icone,
    required this.sobre,
    required this.indicado,
    required this.cuidadosAntes,
    required this.cuidadosDepois,
    required this.cicatrizacao,
    required this.alertas,
    this.variacoes = const [],
  });
}

class ProcedureDetailPage extends StatelessWidget {
  const ProcedureDetailPage({
    super.key,
    required this.procedimento,
    required this.onBack,
  });

  final ProcedureInfo procedimento;
  final VoidCallback onBack;
  static const bordo = Color(0xFF49000E);

  Widget _secao(String titulo, String texto, IconData icone) {
    return Card(
      color: Colors.white,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 11),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xFFEDE5E1)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icone, color: bordo, size: 21),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    titulo,
                    style: const TextStyle(
                      color: bordo,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 9),
            Text(texto, style: const TextStyle(height: 1.45)),
          ],
        ),
      ),
    );
  }

  Widget _lista(String titulo, List<String> itens, IconData icone) {
    return Card(
      color: Colors.white,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 11),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xFFEDE5E1)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icone, color: bordo, size: 21),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    titulo,
                    style: const TextStyle(
                      color: bordo,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final item in itens)
              Padding(
                padding: const EdgeInsets.only(top: 7),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: Icon(Icons.circle, size: 6, color: bordo),
                    ),
                    const SizedBox(width: 9),
                    Expanded(child: Text(item, style: const TextStyle(height: 1.4))),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _imagemAntesDepois(String caminho) {
    return Card(
      color: Colors.white,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 11),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xFFEDE5E1)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.compare_outlined, color: bordo, size: 21),
                SizedBox(width: 9),
                Expanded(
                  child: Text(
                    'Antes e depois',
                    style: TextStyle(
                      color: bordo,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.asset(
                caminho,
                width: double.infinity,
                height: 280,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => Container(
                  width: double.infinity,
                  height: 180,
                  alignment: Alignment.center,
                  color: const Color(0xFFF2E3DA),
                  child: const Text(
                    'Não foi possível carregar a imagem.',
                    style: TextStyle(color: bordo),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _informacoesRetoque() {
    final titulo = procedimento.titulo.toLowerCase();

    if (titulo.contains('nanoblading') ||
        titulo.contains('micropigmentação shadow')) {
      return _secao(
        'Informações sobre retoques',
        'Até 60 dias: R\$ 150,00\nAté 1 ano: R\$ 200,00',
        Icons.autorenew,
      );
    }

    if (titulo.contains('neutralização labial')) {
      return _secao(
        'Informações sobre retoques',
        'Após a primeira sessão, as próximas sessões possuem valores especiais.\n'
            'De 30 a 40 dias: R\$ 100,00\n'
            'Até 60 dias: R\$ 150,00\n'
            'Até 1 ano: R\$ 170,00',
        Icons.autorenew,
      );
    }

    if (titulo.contains('revitalização labial') ||
        titulo.contains('efeito batom')) {
      return _secao(
        'Informações sobre retoques',
        'Valor do retoque: R\$ 200,00',
        Icons.autorenew,
      );
    }

    return _secao(
      'Informações sobre retoques',
      'Para valores de retoque, consulte a Kell.',
      Icons.info_outline,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFAF5F1),
      appBar: AppBar(
        backgroundColor: const Color(0xFFFAF5F1),
        foregroundColor: bordo,
        leading: IconButton(
          tooltip: 'Voltar',
          icon: const Icon(Icons.arrow_back),
          onPressed: onBack,
        ),
        title: const Text('Detalhes do procedimento'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          if (procedimento.imagem.isNotEmpty) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(17),
              child: ClipRect(
                child: Transform.scale(
                  scale: procedimento.imagem == 'assets/brow_lamination.jpeg' ? 1.35 : 1.0,
                  alignment: Alignment.topCenter,
                  child: Image.asset(
                    procedimento.imagem,
                    height: 225,
                    width: double.infinity,
                    fit: BoxFit.cover,
                    alignment:
                    (procedimento.imagem == 'assets/micro_nano.png' ||
                        procedimento.imagem == 'assets/micro_sobrancelhas.png')
                        ? const Alignment(0, -0.45)
                        : Alignment.center,
                    errorBuilder: (_, _, _) => Container(
                      height: 225,
                      color: const Color(0xFFF2E3DA),
                      child: Icon(procedimento.icone, size: 70, color: bordo),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],
          Text(
            procedimento.titulo,
            style: const TextStyle(
              color: bordo,
              fontSize: 22,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 12),
          if (procedimento.imagemAntesDepois != null) ...[
            _imagemAntesDepois(procedimento.imagemAntesDepois!),
          ],
          _informacoesRetoque(),
          _secao('O que é', procedimento.sobre, Icons.info_outline),
          _secao('Para quem pode ser indicado', procedimento.indicado, Icons.favorite_border),
          _lista('Cuidados antes da sessão', procedimento.cuidadosAntes, Icons.checklist),
          _lista('Cuidados depois da sessão', procedimento.cuidadosDepois, Icons.spa_outlined),
          _secao('Cicatrização e resultado', procedimento.cicatrizacao, Icons.hourglass_bottom),
          _secao('Atenção e precauções', procedimento.alertas, Icons.health_and_safety_outlined),
          const SizedBox(height: 5),
          const Text(
            'Cada pele reage de uma forma. A avaliação e as orientações '
                'individuais da profissional devem prevalecer. Este guia é informativo '
                'e não substitui orientação médica.',
            style: TextStyle(color: Colors.black54, fontSize: 12, height: 1.4),
          ),
        ],
      ),
    );
  }
}

// ---------- Painel administrativo ----------
class AdminHomePage extends StatefulWidget {
  const AdminHomePage({super.key});

  @override
  State<AdminHomePage> createState() => _AdminHomePageState();
}

class _AdminHomePageState extends State<AdminHomePage> {
  static const bordo = Color(0xFF49000E);
  static const fundo = Color(0xFFFAF5F1);

  static const Map<String, String> nomesAbas = {
    'inicio': 'Início',
    'agenda': 'Agenda',
    'calendario': 'Calendário',
    'bloqueios': 'Bloqueios',
    'remarcar': 'Remarcações',
    'clientes': 'Clientes',
    'servicos': 'Serviços',
    'financeiro': 'Financeiro',
  };

  static const Map<String, IconData> iconesAbas = {
    'inicio': Icons.home_outlined,
    'agenda': Icons.calendar_month_outlined,
    'calendario': Icons.calendar_view_week_outlined,
    'bloqueios': Icons.block_outlined,
    'remarcar': Icons.event_repeat_outlined,
    'clientes': Icons.people_outline,
    'servicos': Icons.design_services_outlined,
    'financeiro': Icons.account_balance_wallet_outlined,
  };

  static const List<String> atalhosPadrao = [
    'calendario', 'bloqueios', 'remarcar',
  ];

  List<String> atalhos = List<String>.from(atalhosPadrao);
  String abaAtual = 'calendario';
  bool carregandoPreferencias = true;
  bool salvandoPreferencias = false;

  DocumentReference<Map<String, dynamic>> get _adminRef {
    final uid = FirebaseAuth.instance.currentUser!.uid;
    return FirebaseFirestore.instance.collection('administradores').doc(uid);
  }

  @override
  void initState() {
    super.initState();
    _carregarPreferencias();
  }

  Future<void> _carregarPreferencias() async {
    try {
      final doc = await _adminRef.get();
      final valor = doc.data()?['atalhosPainel'];
      if (valor is List) {
        final validos = valor.whereType<String>()
            .where(nomesAbas.containsKey).toSet().toList();
        if (validos.isNotEmpty && validos.length <= 5) {
          atalhos = validos;
          if (!atalhos.contains(abaAtual)) abaAtual = atalhos.first;
        }
      }
    } catch (e) {
      debugPrint('Não foi possível carregar os atalhos do painel: $e');
    } finally {
      if (mounted) setState(() => carregandoPreferencias = false);
    }
  }

  Future<void> _salvarPreferencias(List<String> novosAtalhos) async {
    if (novosAtalhos.isEmpty || novosAtalhos.length > 5 ||
        novosAtalhos.toSet().length != novosAtalhos.length) {
      return;
    }
    setState(() => salvandoPreferencias = true);
    try {
      await _adminRef.set({'atalhosPainel': novosAtalhos}, SetOptions(merge: true));
      if (!mounted) return;
      setState(() {
        atalhos = List<String>.from(novosAtalhos);
        if (!atalhos.contains(abaAtual)) abaAtual = atalhos.first;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Atalhos salvos com sucesso.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Não foi possível salvar as configurações. Confira as regras do Firestore.')),
      );
    } finally {
      if (mounted) setState(() => salvandoPreferencias = false);
    }
  }

  Widget _pagina(String id) {
    switch (id) {
      case 'inicio': return const AdminDashboardPage();
      case 'agenda': return const AdminBookingsPage();
      case 'calendario': return const AdminCalendarPage();
      case 'bloqueios': return const AdminBlocksPage();
      case 'remarcar': return const AdminReschedulePage();
      case 'clientes': return const AdminClientsPage();
      case 'servicos': return const AdminServicesPage();
      case 'financeiro': return const AdminFinancePage();
      case 'configuracoes':
        return AdminSettingsPage(
          selecionados: atalhos,
          salvando: salvandoPreferencias,
          onSalvar: _salvarPreferencias,
        );
      default: return const AdminDashboardPage();
    }
  }

  void _abrirAba(String id) {
    Navigator.of(context).pop();
    setState(() => abaAtual = id);
  }

  Future<void> sair() async {
    await FirebaseAuth.instance.signOut();
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const LoginPage()),
          (route) => false,
    );
  }

  Widget _iconeComContador(String id) {
    final icone = Icon(iconesAbas[id] ?? Icons.circle_outlined, color: bordo);
    if (id != 'remarcar') return icone;
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('solicitacoes_remarcacao')
          .where('status', isEqualTo: 'aguardando_admin').snapshots(),
      builder: (context, snapshot) {
        final quantidade = snapshot.data?.docs.length ?? 0;
        return Badge(
          isLabelVisible: quantidade > 0,
          label: Text(quantidade > 99 ? '99+' : '$quantidade'),
          backgroundColor: Colors.red.shade700,
          child: icone,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: fundo,
      appBar: AppBar(
        backgroundColor: fundo,
        foregroundColor: bordo,
        leading: Builder(
          builder: (context) => IconButton(
            tooltip: 'Abrir menu',
            icon: const Icon(Icons.menu),
            onPressed: () => Scaffold.of(context).openDrawer(),
          ),
        ),
        title: const Text('Studio Kell Napoleão',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
        actions: [
          IconButton(tooltip: 'Sair', onPressed: sair, icon: const Icon(Icons.logout)),
        ],
      ),
      drawer: Drawer(
        backgroundColor: fundo,
        child: SafeArea(
          child: Column(
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(20, 24, 16, 20),
                color: const Color(0xFFF2E3DA),
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.spa_outlined, color: bordo, size: 34),
                    SizedBox(height: 10),
                    Text('Studio Kell Napoleão', style: TextStyle(color: bordo, fontSize: 18, fontWeight: FontWeight.bold)),
                    Text('Painel administrativo', style: TextStyle(color: bordo)),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  children: [
                    for (final id in nomesAbas.keys)
                      ListTile(
                        leading: Icon(iconesAbas[id], color: bordo),
                        title: Text(nomesAbas[id]!),
                        selected: abaAtual == id,
                        selectedTileColor: const Color(0xFFD8B7A6).withValues(alpha: .35),
                        trailing: id == 'remarcar'
                            ? StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                          stream: FirebaseFirestore.instance.collection('solicitacoes_remarcacao').where('status', isEqualTo: 'aguardando_admin').snapshots(),
                          builder: (context, snap) {
                            final n = snap.data?.docs.length ?? 0;
                            return n == 0 ? const SizedBox.shrink() : Badge(label: Text('$n'));
                          },
                        )
                            : null,
                        onTap: () => _abrirAba(id),
                      ),
                    const Divider(),
                    ListTile(
                      leading: const Icon(Icons.settings_outlined, color: bordo),
                      title: const Text('Configurações'),
                      selected: abaAtual == 'configuracoes',
                      onTap: () => _abrirAba('configuracoes'),
                    ),
                    ListTile(
                      leading: const Icon(Icons.logout, color: bordo),
                      title: const Text('Sair da conta'),
                      onTap: () { Navigator.pop(context); sair(); },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      body: carregandoPreferencias
          ? const Center(child: CircularProgressIndicator(color: bordo))
          : _pagina(abaAtual),
      bottomNavigationBar: carregandoPreferencias ? null : NavigationBar(
        backgroundColor: fundo,
        indicatorColor: const Color(0xFFD8B7A6),
        labelBehavior: NavigationDestinationLabelBehavior.onlyShowSelected,
        selectedIndex: atalhos.contains(abaAtual) ? atalhos.indexOf(abaAtual) : 0,
        onDestinationSelected: (i) => setState(() => abaAtual = atalhos[i]),
        destinations: [
          for (final id in atalhos)
            NavigationDestination(icon: _iconeComContador(id), label: nomesAbas[id]!),
        ],
      ),
    );
  }
}

class AdminDashboardPage extends StatelessWidget {
  const AdminDashboardPage({super.key});
  static const bordo = Color(0xFF49000E);

  @override
  Widget build(BuildContext context) {
    final hoje = DateTime.now();
    final inicio = DateTime(hoje.year, hoje.month, hoje.day);
    final fim = inicio.add(const Duration(days: 1));
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('agendamentos').snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) return const Center(child: Text('Não foi possível carregar o resumo.'));
        if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator(color: bordo));
        final todos = snapshot.data?.docs ?? [];
        final doDia = todos.where((doc) {
          final dados = doc.data();
          final ts = dados['dataHora'];
          return ts is Timestamp && !ts.toDate().isBefore(inicio) && ts.toDate().isBefore(fim) && dados['status'] != 'cancelado';
        }).toList()..sort((a,b) => (a.data()['dataHora'] as Timestamp).compareTo(b.data()['dataHora'] as Timestamp));
        return ListView(padding: const EdgeInsets.all(16), children: [
          const Text('Bem-vinda!', style: TextStyle(color: bordo, fontSize: 24, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          const Text('Resumo do seu estúdio para hoje.'),
          const SizedBox(height: 16),
          Card(color: const Color(0xFFF2E3DA), child: Padding(padding: const EdgeInsets.all(18), child: Row(children: [
            const Icon(Icons.calendar_today, color: bordo, size: 30), const SizedBox(width: 14),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${doDia.length}', style: const TextStyle(color: bordo, fontSize: 28, fontWeight: FontWeight.bold)),
              const Text('procedimentos hoje', style: TextStyle(color: bordo)),
            ])),
          ]))),
          const SizedBox(height: 12),
          StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: FirebaseFirestore.instance.collection('solicitacoes_remarcacao').where('status', isEqualTo: 'aguardando_admin').snapshots(),
            builder: (context, rs) {
              final pendentes = rs.data?.docs.length ?? 0;
              return Card(color: Colors.white, child: ListTile(
                leading: const Icon(Icons.event_repeat, color: bordo),
                title: const Text('Remarcações pendentes'),
                trailing: Badge(isLabelVisible: pendentes > 0, label: Text('$pendentes')),
                subtitle: Text(pendentes == 0 ? 'Nenhuma solicitação aguardando.' : '$pendentes solicitação(ões) aguardando sua análise.'),
              ));
            },
          ),
          const SizedBox(height: 12),
          const Text('Próximos procedimentos', style: TextStyle(color: bordo, fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          if (doDia.isEmpty) const Card(child: Padding(padding: EdgeInsets.all(16), child: Text('Nenhum procedimento agendado para hoje.'))),
          for (final doc in doDia.take(8)) _AdminDashboardBooking(doc: doc),
        ]);
      },
    );
  }
}

class _AdminDashboardBooking extends StatelessWidget {
  const _AdminDashboardBooking({required this.doc});
  static const bordo = Color(0xFF49000E);
  final QueryDocumentSnapshot<Map<String, dynamic>> doc;
  @override
  Widget build(BuildContext context) {
    final dados = doc.data();
    final ts = dados['dataHora'] as Timestamp;
    final uid = dados['uid'] as String? ?? '';
    return Card(color: Colors.white, child: FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      future: uid.isEmpty ? null : FirebaseFirestore.instance.collection('clientes').doc(uid).get(),
      builder: (context, snap) {
        final nome = snap.data?.data()?['nome'] as String? ?? 'Cliente';
        return ListTile(
          leading: CircleAvatar(backgroundColor: const Color(0xFFF2E3DA), child: Text('${two(ts.toDate().hour)}:${two(ts.toDate().minute)}', style: const TextStyle(color: bordo, fontSize: 11, fontWeight: FontWeight.bold))),
          title: Text(dados['servico'] as String? ?? 'Procedimento', style: const TextStyle(fontWeight: FontWeight.bold, color: bordo)),
          subtitle: Text(nome),
          trailing: const Icon(Icons.chevron_right, color: bordo),
        );
      },
    ));
  }
}

class AdminSettingsPage extends StatefulWidget {
  const AdminSettingsPage({super.key, required this.selecionados, required this.salvando, required this.onSalvar});
  final List<String> selecionados;
  final bool salvando;
  final Future<void> Function(List<String>) onSalvar;
  @override
  State<AdminSettingsPage> createState() => _AdminSettingsPageState();
}

class _AdminSettingsPageState extends State<AdminSettingsPage> {
  static const bordo = Color(0xFF49000E);
  static const Map<String, String> nomes = {
    'inicio': 'Início', 'agenda': 'Agenda', 'calendario': 'Calendário', 'bloqueios': 'Bloqueios',
    'remarcar': 'Remarcações', 'clientes': 'Clientes', 'servicos': 'Serviços', 'financeiro': 'Financeiro',
  };
  static const Map<String, IconData> icones = {
    'inicio': Icons.home_outlined, 'agenda': Icons.calendar_month_outlined, 'calendario': Icons.calendar_view_week_outlined,
    'bloqueios': Icons.block_outlined, 'remarcar': Icons.event_repeat_outlined,
    'clientes': Icons.people_outline, 'servicos': Icons.design_services_outlined,
    'financeiro': Icons.account_balance_wallet_outlined,
  };
  late List<String> selecionados;
  @override
  void initState() { super.initState(); selecionados = List<String>.from(widget.selecionados); }

  void _alternar(String id, bool marcado) {
    setState(() {
      if (marcado && !selecionados.contains(id)) {
        if (selecionados.length >= 5) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Você pode escolher no máximo 5 atalhos.')));
          return;
        }
        selecionados.add(id);
      } else if (!marcado) {
        if (selecionados.length <= 1) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Mantenha pelo menos um atalho na barra inferior.')));
          return;
        }
        selecionados.remove(id);
      }
    });
  }

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(16), children: [
    const Text('Configurações', style: TextStyle(color: bordo, fontSize: 22, fontWeight: FontWeight.bold)),
    const SizedBox(height: 6),
    const Text('Escolha de 1 a 5 funcionalidades para deixar na barra inferior. Todas continuam disponíveis no menu de três traços.'),
    const SizedBox(height: 16),
    Text('Atalhos selecionados (${selecionados.length}/5)', style: const TextStyle(color: bordo, fontWeight: FontWeight.bold)),
    const SizedBox(height: 8),
    if (selecionados.isEmpty) const Text('Selecione pelo menos um atalho.'),
    ReorderableListView(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: false,
      onReorderItem: (oldIndex, newIndex) => setState(() {
        final item = selecionados.removeAt(oldIndex);
        selecionados.insert(newIndex, item);
      }),
      children: [
        for (var i = 0; i < selecionados.length; i++)
          Card(
            key: ValueKey(selecionados[i]),
            color: const Color(0xFFF2E3DA),
            child: ListTile(
              leading: ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_handle, color: bordo)),
              title: Text(nomes[selecionados[i]]!, style: const TextStyle(color: bordo)),
              trailing: IconButton(icon: const Icon(Icons.close, color: bordo), onPressed: () => _alternar(selecionados[i], false)),
            ),
          ),
      ],
    ),
    const Divider(height: 28),
    const Text('Adicionar funcionalidades', style: TextStyle(color: bordo, fontWeight: FontWeight.bold)),
    for (final entry in nomes.entries)
      CheckboxListTile(
        value: selecionados.contains(entry.key),
        activeColor: bordo,
        secondary: Icon(icones[entry.key], color: bordo),
        title: Text(entry.value),
        controlAffinity: ListTileControlAffinity.trailing,
        onChanged: (v) => _alternar(entry.key, v ?? false),
      ),
    const SizedBox(height: 12),
    FilledButton.icon(
      onPressed: widget.salvando || selecionados.isEmpty ? null : () => widget.onSalvar(selecionados),
      icon: widget.salvando ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.save_outlined),
      label: Text(widget.salvando ? 'Salvando...' : 'Salvar preferências'),
      style: FilledButton.styleFrom(backgroundColor: bordo, foregroundColor: Colors.white),
    ),
  ]);
}

// ---------- Calendário administrativo: dia, semana e mês ----------
class AdminCalendarPage extends StatefulWidget {
  const AdminCalendarPage({super.key});

  @override
  State<AdminCalendarPage> createState() => _AdminCalendarPageState();
}

class _AdminCalendarPageState extends State<AdminCalendarPage> {
  static const bordo = Color(0xFF49000E);
  static const nude = Color(0xFFD8B7A6);

  String visualizacao = 'Mês';
  DateTime dataSelecionada = DateTime.now();

  String _dataCurta(DateTime data) =>
      '${two(data.day)}/${two(data.month)}/${data.year}';

  String _nomeMes(DateTime data) {
    const meses = [
      'janeiro', 'fevereiro', 'março', 'abril', 'maio', 'junho',
      'julho', 'agosto', 'setembro', 'outubro', 'novembro', 'dezembro',
    ];
    return '${meses[data.month - 1]} de ${data.year}';
  }

  DateTime get _inicioSemana {
    final dia = DateTime(
      dataSelecionada.year,
      dataSelecionada.month,
      dataSelecionada.day,
    );
    return dia.subtract(Duration(days: dia.weekday - 1));
  }

  bool _mesmaData(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  void _navegar(int direcao) {
    setState(() {
      if (visualizacao == 'Mês') {
        dataSelecionada = DateTime(
          dataSelecionada.year,
          dataSelecionada.month + direcao,
          1,
        );
      } else if (visualizacao == 'Semana') {
        dataSelecionada = dataSelecionada.add(Duration(days: 7 * direcao));
      } else {
        dataSelecionada = dataSelecionada.add(Duration(days: direcao));
      }
    });
  }

  Future<void> _escolherData() async {
    final escolhida = await showDatePicker(
      context: context,
      initialDate: dataSelecionada,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
      helpText: 'Escolha uma data',
      cancelText: 'Cancelar',
      confirmText: 'Selecionar',
    );
    if (escolhida != null) {
      setState(() => dataSelecionada = escolhida);
    }
  }

  List<QueryDocumentSnapshot<Map<String, dynamic>>> _agendamentosDoDia(
      List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
      DateTime dia,
      ) {
    final resultado = docs.where((doc) {
      final valor = doc.data()['dataHora'];
      return valor is Timestamp && _mesmaData(valor.toDate(), dia);
    }).toList();
    resultado.sort((a, b) {
      final da = a.data()['dataHora'] as Timestamp;
      final db = b.data()['dataHora'] as Timestamp;
      return da.compareTo(db);
    });
    return resultado;
  }

  Color _corStatus(String status) {
    switch (status) {
      case 'confirmado':
        return Colors.green.shade700;
      case 'aguardando_pagamento':
        return Colors.orange.shade800;
      case 'cancelado':
        return Colors.red.shade700;
      case 'concluido':
      case 'concluído':
        return Colors.blue.shade700;
      default:
        return Colors.blueGrey;
    }
  }

  String _textoStatus(String status) {
    switch (status) {
      case 'confirmado':
        return 'Confirmado';
      case 'aguardando_pagamento':
        return 'Aguardando pagamento';
      case 'cancelado':
        return 'Cancelado';
      case 'concluido':
      case 'concluído':
        return 'Concluído';
      default:
        return status.isEmpty ? 'Status não informado' : status;
    }
  }

  Widget _cabecalhoPeriodo() {
    final texto = visualizacao == 'Mês'
        ? _nomeMes(dataSelecionada)
        : visualizacao == 'Semana'
        ? '${_dataCurta(_inicioSemana)} – ${_dataCurta(_inicioSemana.add(const Duration(days: 6)))}'
        : _dataCurta(dataSelecionada);

    return Row(
      children: [
        IconButton(
          tooltip: 'Período anterior',
          onPressed: () => _navegar(-1),
          icon: const Icon(Icons.chevron_left, color: bordo),
        ),
        Expanded(
          child: InkWell(
            onTap: _escolherData,
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(
                texto,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: bordo,
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: 'Próximo período',
          onPressed: () => _navegar(1),
          icon: const Icon(Icons.chevron_right, color: bordo),
        ),
        IconButton(
          tooltip: 'Ir para hoje',
          onPressed: () => setState(() => dataSelecionada = DateTime.now()),
          icon: const Icon(Icons.today, color: bordo),
        ),
      ],
    );
  }

  Widget _gradeMes(
      List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
      ) {
    final primeiroDia = DateTime(dataSelecionada.year, dataSelecionada.month, 1);
    final quantidadeDias =
        DateTime(dataSelecionada.year, dataSelecionada.month + 1, 0).day;
    final deslocamento = primeiroDia.weekday - 1;
    final quantidadeCelulas = ((deslocamento + quantidadeDias + 6) ~/ 7) * 7;
    const diasSemana = ['Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb', 'Dom'];

    return Column(
      children: [
        Row(
          children: [
            for (final dia in diasSemana)
              Expanded(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      dia,
                      style: const TextStyle(
                        color: Colors.black54,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: quantidadeCelulas,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
            mainAxisSpacing: 4,
            crossAxisSpacing: 4,
            childAspectRatio: 0.9,
          ),
          itemBuilder: (context, index) {
            final numeroDia = index - deslocamento + 1;
            if (numeroDia < 1 || numeroDia > quantidadeDias) {
              return const SizedBox.shrink();
            }

            final dia = DateTime(
              dataSelecionada.year,
              dataSelecionada.month,
              numeroDia,
            );
            final quantidade = _agendamentosDoDia(docs, dia).length;
            final selecionado = _mesmaData(dia, dataSelecionada);
            final hoje = _mesmaData(dia, DateTime.now());

            return InkWell(
              onTap: () => setState(() {
                dataSelecionada = dia;
                visualizacao = 'Dia';
              }),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                decoration: BoxDecoration(
                  color: selecionado ? nude : Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: hoje ? bordo : const Color(0xFFEDE5E1),
                    width: hoje ? 1.5 : 0.7,
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      '$numeroDia',
                      style: TextStyle(
                        color: bordo,
                        fontWeight: selecionado || hoje
                            ? FontWeight.bold
                            : FontWeight.normal,
                      ),
                    ),
                    const SizedBox(height: 3),
                    if (quantidade > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: bordo,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '$quantidade',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      )
                    else
                      const SizedBox(height: 11),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _seletorSemana(
      List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
      ) {
    const nomes = ['Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb', 'Dom'];
    return Row(
      children: [
        for (var i = 0; i < 7; i++)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: InkWell(
                onTap: () => setState(
                      () => dataSelecionada = _inicioSemana.add(Duration(days: i)),
                ),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 2),
                  decoration: BoxDecoration(
                    color: _mesmaData(
                      _inicioSemana.add(Duration(days: i)),
                      dataSelecionada,
                    )
                        ? nude
                        : Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFEDE5E1)),
                  ),
                  child: Column(
                    children: [
                      Text(
                        nomes[i],
                        style: const TextStyle(fontSize: 10, color: Colors.black54),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${_inicioSemana.add(Duration(days: i)).day}',
                        style: const TextStyle(
                          color: bordo,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${_agendamentosDoDia(docs, _inicioSemana.add(Duration(days: i))).length}',
                        style: const TextStyle(fontSize: 9, color: bordo),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _cartaoAgendamento(
      QueryDocumentSnapshot<Map<String, dynamic>> doc,
      ) {
    final dados = doc.data();
    final timestamp = dados['dataHora'];
    final data = timestamp is Timestamp ? timestamp.toDate() : null;
    final uid = dados['uid'] as String? ?? '';
    final status = dados['status'] as String? ?? '';
    final cor = _corStatus(status);

    return FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      future: uid.isEmpty
          ? null
          : FirebaseFirestore.instance.collection('clientes').doc(uid).get(),
      builder: (context, clienteSnapshot) {
        final cliente = clienteSnapshot.data?.data();
        final nome = cliente?['nome'] as String? ??
            (uid.isEmpty ? 'Cliente não identificado' : 'Cliente');
        final telefone = cliente?['telefone'] as String? ?? '';
        final hora = data == null ? '--:--' : '${two(data.hour)}:${two(data.minute)}';
        final valor = dados['valorTotal'];

        return Card(
          elevation: 0,
          color: Colors.white,
          margin: const EdgeInsets.only(bottom: 9),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: Color(0xFFEDE5E1)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 58,
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF2E3DA),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    hora,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: bordo,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        dados['servico'] as String? ?? 'Procedimento',
                        style: const TextStyle(
                          color: bordo,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(nome, style: const TextStyle(fontSize: 13)),
                      if (telefone.isNotEmpty)
                        Text(
                          formatarTelefone(telefone),
                          style: const TextStyle(
                            color: Colors.black54,
                            fontSize: 12,
                          ),
                        ),
                      if (data != null)
                        Text(
                          _dataCurta(data),
                          style: const TextStyle(
                            color: Colors.black54,
                            fontSize: 12,
                          ),
                        ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: cor.withValues(alpha: 0.10),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              _textoStatus(status),
                              style: TextStyle(
                                color: cor,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (dados['duracaoMinutos'] is num)
                            Text(
                              '${(dados['duracaoMinutos'] as num).toInt()} min',
                              style: const TextStyle(
                                color: Colors.black54,
                                fontSize: 11,
                              ),
                            ),
                          if (valor is num)
                            Text(
                              brl(valor.toDouble()),
                              style: const TextStyle(
                                color: bordo,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _listaDoDia(
      List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
      DateTime dia,
      ) {
    final doDia = _agendamentosDoDia(docs, dia);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 12, 2, 9),
          child: Text(
            '${_dataCurta(dia)} • ${doDia.where((d) => d.data()['status'] != 'cancelado').length} procedimento(s)',
            style: const TextStyle(
              color: bordo,
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        if (doDia.isEmpty)
          const Card(
            color: Colors.white,
            child: Padding(
              padding: EdgeInsets.all(18),
              child: Center(
                child: Text(
                  'Nenhum procedimento neste dia.',
                  style: TextStyle(color: Colors.black54),
                ),
              ),
            ),
          )
        else
          for (final doc in doDia) _cartaoAgendamento(doc),
      ],
    );
  }

  Widget _conteudoCalendario(
      List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
      ) {
    if (visualizacao == 'Mês') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _gradeMes(docs),
          const SizedBox(height: 10),
          _listaDoDia(docs, dataSelecionada),
        ],
      );
    }

    if (visualizacao == 'Semana') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _seletorSemana(docs),
          const SizedBox(height: 10),
          for (var i = 0; i < 7; i++)
            _listaDoDia(docs, _inicioSemana.add(Duration(days: i))),
        ],
      );
    }

    return _listaDoDia(docs, dataSelecionada);
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('agendamentos').snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Center(
            child: Text('Não foi possível carregar o calendário.'),
          );
        }
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(
            child: CircularProgressIndicator(color: bordo),
          );
        }

        final docs = snapshot.data?.docs.toList() ?? [];
        docs.removeWhere((doc) => doc.data()['dataHora'] is! Timestamp);
        docs.sort((a, b) {
          final da = a.data()['dataHora'] as Timestamp;
          final db = b.data()['dataHora'] as Timestamp;
          return da.compareTo(db);
        });

        return ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
          children: [
            const Text(
              'Calendário de procedimentos',
              style: TextStyle(
                color: bordo,
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 10),
            Card(
              color: const Color(0xFFF2E3DA),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  children: [
                    const Icon(Icons.event_available, color: bordo, size: 26),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('PROCEDIMENTOS EM ${_dataCurta(dataSelecionada)}',
                              style: const TextStyle(color: bordo, fontSize: 11, fontWeight: FontWeight.w600)),
                          Text(
                            '${_agendamentosDoDia(docs, dataSelecionada).where((d) => d.data()['status'] != 'cancelado').length} procedimentos agendados',
                            style: const TextStyle(color: bordo, fontSize: 19, fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'Dia', label: Text('Dia'), icon: Icon(Icons.today)),
                ButtonSegment(value: 'Semana', label: Text('Semana'), icon: Icon(Icons.view_week)),
                ButtonSegment(value: 'Mês', label: Text('Mês'), icon: Icon(Icons.calendar_month)),
              ],
              selected: {visualizacao},
              onSelectionChanged: (selecionados) {
                setState(() => visualizacao = selecionados.first);
              },
              style: SegmentedButton.styleFrom(
                selectedBackgroundColor: nude,
                selectedForegroundColor: bordo,
              ),
            ),
            const SizedBox(height: 8),
            _cabecalhoPeriodo(),
            const SizedBox(height: 4),
            _conteudoCalendario(docs),
          ],
        );
      },
    );
  }
}

// ---------- Bloqueios de datas e horários (administrativo) ----------
class AdminBlocksPage extends StatelessWidget {
  const AdminBlocksPage({super.key});

  static const bordo = Color(0xFF49000E);

  Future<void> _novoBloqueio(BuildContext context) async {
    final resultado = await showDialog<_DadosBloqueio>(
      context: context,
      builder: (_) => const _BloqueioDialog(),
    );
    if (resultado == null) return;

    final banco = FirebaseFirestore.instance;
    final data = chaveData(resultado.data);
    final id = resultado.tipo == 'dia'
        ? 'dia_$data'
        : 'hora_${data}_${resultado.hora!.substring(0, 2)}';
    final referencia = banco.collection('bloqueios').doc(id);

    try {
      await banco.runTransaction((transacao) async {
        final referenciasVerificacao = resultado.tipo == 'dia'
            ? [
          for (final h in [9, 10, 11, 13, 14, 15, 16, 17])
            banco.collection('horarios').doc('${data}_${two(h)}'),
        ]
            : [
          banco.collection('horarios').doc(
            '${data}_${resultado.hora!.substring(0, 2)}',
          ),
        ];
        final reservas = <DocumentSnapshot<Map<String, dynamic>>>[];
        final reservasTemporarias = <DocumentSnapshot<Map<String, dynamic>>>[];
        for (final ref in referenciasVerificacao) {
          reservas.add(await transacao.get(ref));
          reservasTemporarias.add(await transacao.get(
            banco.collection('reservas_remarcacao').doc(ref.id),
          ));
        }
        if (reservas.any((reserva) => reserva.exists) ||
            reservasTemporarias.any((reserva) => reserva.exists)) {
          throw StateError(resultado.tipo == 'dia'
              ? 'Não é possível bloquear o dia: já existe horário reservado ou uma remarcação pendente.'
              : 'Este horário já está reservado ou há uma remarcação pendente.');
        }
        transacao.set(referencia, {
          'data': data,
          'tipo': resultado.tipo,
          if (resultado.tipo == 'hora') 'hora': resultado.hora,
          'criadoEm': FieldValue.serverTimestamp(),
        });
      });
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Bloqueio cadastrado com sucesso.'),
        ));
      }
    } on StateError catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } on FirebaseException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(e.code == 'permission-denied'
              ? 'Sem permissão para cadastrar bloqueios. Confira as regras do Firestore.'
              : 'Não foi possível cadastrar o bloqueio.'),
        ));
      }
    }
  }

  Future<void> _excluir(BuildContext context, String id) async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remover bloqueio?'),
        content: const Text('A data ou horário ficará disponível novamente para agendamento.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Remover')),
        ],
      ),
    );
    if (confirmar == true) {
      await FirebaseFirestore.instance.collection('bloqueios').doc(id).delete();
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('bloqueios').snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Center(child: Text('Não foi possível carregar os bloqueios.'));
        }
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator(color: bordo));
        }
        final docs = snapshot.data?.docs.toList() ?? [];
        docs.sort((a, b) {
          final da = a.data()['data'] as String? ?? '';
          final db = b.data()['data'] as String? ?? '';
          final cmp = da.compareTo(db);
          if (cmp != 0) return cmp;
          return (a.data()['hora'] as String? ?? '').compareTo(b.data()['hora'] as String? ?? '');
        });
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text('Gerenciar disponibilidade', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: bordo)),
            const SizedBox(height: 6),
            const Text('Bloqueie um dia inteiro ou um horário específico para impedir novos agendamentos.'),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: () => _novoBloqueio(context),
              icon: const Icon(Icons.add),
              label: const Text('Bloquear data ou horário'),
              style: FilledButton.styleFrom(backgroundColor: bordo),
            ),
            const SizedBox(height: 16),
            if (docs.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text('Nenhum bloqueio cadastrado.', textAlign: TextAlign.center),
              ),
            for (final doc in docs)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.event_busy, color: bordo),
                  title: Text(doc.data()['tipo'] == 'dia'
                      ? 'Dia inteiro • ${doc.data()['data'] ?? ''}'
                      : '${doc.data()['data'] ?? ''} • ${doc.data()['hora'] ?? ''}'),
                  subtitle: Text(doc.data()['tipo'] == 'dia' ? 'Sem atendimento nesta data' : 'Horário indisponível'),
                  trailing: IconButton(
                    tooltip: 'Remover bloqueio',
                    icon: const Icon(Icons.delete_outline, color: bordo),
                    onPressed: () => _excluir(context, doc.id),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _DadosBloqueio {
  final DateTime data;
  final String tipo;
  final String? hora;
  const _DadosBloqueio(this.data, this.tipo, this.hora);
}

class _BloqueioDialog extends StatefulWidget {
  const _BloqueioDialog();
  @override
  State<_BloqueioDialog> createState() => _BloqueioDialogState();
}

class _BloqueioDialogState extends State<_BloqueioDialog> {
  DateTime data = DateTime.now().add(const Duration(days: 1));
  String tipo = 'dia';
  String hora = '09:00';
  static const horarios = ['09:00', '10:00', '11:00', '13:00', '14:00', '15:00', '16:00', '17:00'];

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Novo bloqueio'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          OutlinedButton.icon(
            onPressed: () async {
              final escolhida = await showDatePicker(
                context: context,
                initialDate: data,
                firstDate: DateTime.now(),
                lastDate: DateTime.now().add(const Duration(days: 365)),
                selectableDayPredicate: (d) => d.weekday != DateTime.sunday,
              );
              if (escolhida != null) setState(() => data = escolhida);
            },
            icon: const Icon(Icons.calendar_month),
            label: Text('${two(data.day)}/${two(data.month)}/${data.year}'),
          ),
          const SizedBox(height: 12),
          RadioGroup<String>(
            groupValue: tipo,
            onChanged: (value) {
              if (value != null) {
                setState(() => tipo = value);
              }
            },
            child: Column(
              children: [
                RadioListTile<String>(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Bloquear o dia inteiro'),
                  value: 'dia',
                ),
                RadioListTile<String>(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Bloquear um horário'),
                  value: 'hora',
                ),
              ],
            ),
          ),
          if (tipo == 'hora')
            DropdownButtonFormField<String>(
              initialValue: hora,
              decoration: const InputDecoration(labelText: 'Horário'),
              items: [for (final h in horarios) DropdownMenuItem(value: h, child: Text(h))],
              onChanged: (v) => setState(() => hora = v ?? hora),
            ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          onPressed: () => Navigator.pop(context, _DadosBloqueio(data, tipo, tipo == 'hora' ? hora : null)),
          child: const Text('Salvar bloqueio'),
        ),
      ],
    );
  }
}

class AdminBookingsPage extends StatelessWidget {
  const AdminBookingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('agendamentos').snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Center(
            child: Text('Não foi possível carregar os agendamentos.'),
          );
        }
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(
            child: CircularProgressIndicator(color: Color(0xFF49000E)),
          );
        }

        final docs = snapshot.data?.docs.toList() ?? [];
        docs.sort((a, b) {
          final aData = a.data()['dataHora'];
          final bData = b.data()['dataHora'];
          if (aData is! Timestamp || bData is! Timestamp) return 0;
          return aData.compareTo(bData);
        });

        if (docs.isEmpty) {
          return const Center(child: Text('Ainda não há agendamentos.'));
        }

// Agrupa pelo UID do Firebase. Agendamentos sem UID ficam separados.
        final Map<String, List<QueryDocumentSnapshot<Map<String, dynamic>>>>
        grupos = {};
        for (final doc in docs) {
          final uid = doc.data()['uid'] as String? ?? '';
          final chave = uid.isEmpty ? 'sem_uid_${doc.id}' : uid;
          grupos.putIfAbsent(chave, () => []).add(doc);
        }

        final gruposOrdenados = grupos.entries.toList()
          ..sort((a, b) {
            final aData = a.value.first.data()['dataHora'];
            final bData = b.value.first.data()['dataHora'];
            if (aData is! Timestamp || bData is! Timestamp) return 0;
            return aData.compareTo(bData);
          });

        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              'Clientes com agendamentos (${grupos.length})',
              style: const TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.bold,
                color: Color(0xFF49000E),
              ),
            ),
            const SizedBox(height: 12),
            for (final grupo in gruposOrdenados)
              _AdminClientBookingsGroup(
                uid: grupo.key.startsWith('sem_uid_') ? '' : grupo.key,
                agendamentos: grupo.value,
              ),
          ],
        );
      },
    );
  }
}

class _AdminClientBookingsGroup extends StatelessWidget {
  const _AdminClientBookingsGroup({
    required this.uid,
    required this.agendamentos,
  });

  final String uid;
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> agendamentos;

  @override
  Widget build(BuildContext context) {
    final quantidade = agendamentos.length;

    return FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      future: uid.isEmpty
          ? null
          : FirebaseFirestore.instance.collection('clientes').doc(uid).get(),
      builder: (context, clienteSnapshot) {
        final cliente = clienteSnapshot.data?.data();
        final nome = uid.isEmpty
            ? 'Cliente não identificado'
            : (cliente?['nome'] as String? ??
            (clienteSnapshot.connectionState == ConnectionState.waiting
                ? 'Carregando cliente...'
                : 'Nome não encontrado'));
        final telefone = cliente?['telefone'] as String? ?? '';

        return Card(
          color: Colors.white,
          margin: const EdgeInsets.only(bottom: 10),
          child: ExpansionTile(
            leading: const CircleAvatar(
              backgroundColor: Color(0xFFF2E3DA),
              child: Icon(Icons.person_outline, color: Color(0xFF49000E)),
            ),
            title: Row(
              children: [
                Expanded(
                  child: Text(
                    nome,
                    style: const TextStyle(
                      color: Color(0xFF49000E),
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                if (quantidade > 1)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF2E3DA),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      '$quantidade procedimentos',
                      style: const TextStyle(
                        color: Color(0xFF49000E),
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
            subtitle: Text(
              telefone.isNotEmpty
                  ? telefone
                  : (uid.isEmpty ? 'Sem cadastro vinculado' : 'Telefone não informado'),
            ),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            children: [
              const Divider(height: 1),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  quantidade > 1
                      ? 'Procedimentos agendados'
                      : 'Detalhes do agendamento',
                  style: const TextStyle(
                    color: Color(0xFF49000E),
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              for (var i = 0; i < agendamentos.length; i++) ...[
                _AdminBookingDetail(agendamento: agendamentos[i]),
                if (i < agendamentos.length - 1)
                  const Divider(height: 14),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _AdminBookingDetail extends StatelessWidget {
  const _AdminBookingDetail({required this.agendamento});

  final QueryDocumentSnapshot<Map<String, dynamic>> agendamento;

  @override
  Widget build(BuildContext context) {
    final dados = agendamento.data();
    final data = dados['dataHora'];
    final quando = data is Timestamp
        ? fmt(data.toDate())
        : 'Data não informada';
    final valor = dados['valorTotal'];
    final status = dados['status'] as String? ?? 'Não informado';
    final duracao = dados['duracaoMinutos'];

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.event_available,
            color: Color(0xFF49000E),
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  dados['servico'] as String? ?? 'Serviço',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 3),
                Text(
                  quando,
                  style: const TextStyle(color: Colors.black54, fontSize: 12),
                ),
                if (duracao is num)
                  Text(
                    '${duracao.toInt()} minutos',
                    style: const TextStyle(color: Colors.black54, fontSize: 12),
                  ),
                const SizedBox(height: 3),
                Text(
                  'Status: $status',
                  style: const TextStyle(color: Colors.black54, fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            valor is num ? brl(valor.toDouble()) : '--',
            style: const TextStyle(
              color: Color(0xFF49000E),
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}

class AdminClientsPage extends StatefulWidget {
  const AdminClientsPage({super.key});

  @override
  State<AdminClientsPage> createState() => _AdminClientsPageState();
}

class _AdminClientsPageState extends State<AdminClientsPage> {
  static const bordo = Color(0xFF49000E);
  final TextEditingController pesquisaController = TextEditingController();
  String pesquisa = '';

  @override
  void dispose() {
    pesquisaController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('clientes').snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Center(
            child: Text('Não foi possível carregar os clientes.'),
          );
        }

        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(
            child: CircularProgressIndicator(color: bordo),
          );
        }

        final docs = snapshot.data?.docs.toList() ?? [];

        docs.sort((a, b) {
          final nomeA = (a.data()['nome'] as String? ?? '').toLowerCase();
          final nomeB = (b.data()['nome'] as String? ?? '').toLowerCase();
          return nomeA.compareTo(nomeB);
        });

        final termo = pesquisa.trim().toLowerCase();
        final clientesFiltrados = docs.where((doc) {
          final dados = doc.data();
          final nome = (dados['nome'] as String? ?? '').toLowerCase();
          final email = (dados['email'] as String? ?? '').toLowerCase();
          return nome.contains(termo) || email.contains(termo);
        }).toList();

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: TextField(
                controller: pesquisaController,
                onChanged: (valor) => setState(() => pesquisa = valor),
                decoration: InputDecoration(
                  hintText: 'Pesquisar por nome ou e-mail',
                  prefixIcon: const Icon(Icons.search, color: bordo),
                  suffixIcon: pesquisa.isEmpty
                      ? null
                      : IconButton(
                    tooltip: 'Limpar pesquisa',
                    onPressed: () {
                      pesquisaController.clear();
                      setState(() => pesquisa = '');
                    },
                    icon: const Icon(Icons.close),
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: bordo),
                  ),
                  filled: true,
                  fillColor: Colors.white,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  termo.isEmpty
                      ? 'Clientes cadastrados (${docs.length})'
                      : 'Resultados (${clientesFiltrados.length}) de ${docs.length} clientes',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: bordo,
                  ),
                ),
              ),
            ),
            Expanded(
              child: clientesFiltrados.isEmpty
                  ? Center(
                child: Text(
                  docs.isEmpty
                      ? 'Ainda não há clientes cadastrados.'
                      : 'Nenhum cliente encontrado.',
                  textAlign: TextAlign.center,
                ),
              )
                  : ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                itemCount: clientesFiltrados.length,
                itemBuilder: (context, index) {
                  final dados = clientesFiltrados[index].data();
                  final nome =
                      dados['nome'] as String? ?? 'Nome não informado';
                  final email = dados['email'] as String? ?? '';
                  final telefone = dados['telefone'] as String? ?? '';
                  final cpf = dados['cpf'] as String? ?? '';

                  return Card(
                    color: Colors.white,
                    margin: const EdgeInsets.only(bottom: 10),
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      leading: const CircleAvatar(
                        backgroundColor: Color(0xFFF2E3DA),
                        child: Icon(
                          Icons.person_outline,
                          color: bordo,
                        ),
                      ),
                      title: Text(
                        nome,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (email.isNotEmpty)
                              Text('E-mail: $email'),
                            if (telefone.isNotEmpty)
                              Text('Telefone: $telefone'),
                            if (cpf.isNotEmpty) Text('CPF: $cpf'),
                          ],
                        ),
                      ),
                      isThreeLine: email.isNotEmpty &&
                          telefone.isNotEmpty &&
                          cpf.isNotEmpty,
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => AdminClientHistoryPage(
                              clienteId: clientesFiltrados[index].id,
                              dadosCliente: dados,
                            ),
                          ),
                        );
                      },
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

// ---------- Ficha e histórico individual da cliente ----------
class AdminClientHistoryPage extends StatefulWidget {
  const AdminClientHistoryPage({
    super.key,
    required this.clienteId,
    required this.dadosCliente,
  });

  final String clienteId;
  final Map<String, dynamic> dadosCliente;

  @override
  State<AdminClientHistoryPage> createState() => _AdminClientHistoryPageState();
}

class _AdminClientHistoryPageState extends State<AdminClientHistoryPage> {
  static const bordo = Color(0xFF49000E);
  final TextEditingController observacoesController = TextEditingController();
  bool carregouObservacoes = false;
  bool salvandoObservacoes = false;

  @override
  void dispose() {
    observacoesController.dispose();
    super.dispose();
  }

  Future<void> salvarObservacoes() async {
    final usuario = FirebaseAuth.instance.currentUser;
    if (usuario == null) return;
    setState(() => salvandoObservacoes = true);
    try {
      await FirebaseFirestore.instance
          .collection('observacoes_clientes')
          .doc(widget.clienteId)
          .set({
        'uidCliente': widget.clienteId,
        'observacoes': observacoesController.text.trim(),
        'atualizadoEm': FieldValue.serverTimestamp(),
        'atualizadoPor': usuario.uid,
      }, SetOptions(merge: true));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Observações salvas com sucesso.')),
        );
      }
    } on FirebaseException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.code == 'permission-denied'
              ? 'As regras do Firestore precisam permitir as observações administrativas.'
              : 'Não foi possível salvar as observações.')),
        );
      }
    } finally {
      if (mounted) setState(() => salvandoObservacoes = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final nome = widget.dadosCliente['nome'] as String? ?? 'Cliente';
    final email = widget.dadosCliente['email'] as String? ?? '';
    final telefone = widget.dadosCliente['telefone'] as String? ?? '';
    final cpf = widget.dadosCliente['cpf'] as String? ?? '';

    return Scaffold(
      backgroundColor: const Color(0xFFFAF5F1),
      appBar: AppBar(
        backgroundColor: const Color(0xFFFAF5F1),
        foregroundColor: bordo,
        title: const Text('Histórico da cliente'),
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance
            .collection('agendamentos')
            .where('uid', isEqualTo: widget.clienteId)
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(child: Text('Não foi possível carregar o histórico.'));
          }
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator(color: bordo));
          }

          final agendamentos = snapshot.data?.docs.toList() ?? [];
          agendamentos.sort((a, b) {
            final da = a.data()['dataHora'];
            final db = b.data()['dataHora'];
            if (da is Timestamp && db is Timestamp) return db.compareTo(da);
            return 0;
          });

          final agora = DateTime.now();
          int concluidos = 0;
          int cancelados = 0;
          int futuros = 0;
          for (final doc in agendamentos) {
            final dados = doc.data();
            final status = dados['status'] as String? ?? '';
            final dh = dados['dataHora'];
            if (status == 'cancelado') {
              cancelados++;
            } else if (dh is Timestamp && dh.toDate().isBefore(agora) && status == 'confirmado') {
              concluidos++;
            } else if (dh is Timestamp && !dh.toDate().isBefore(agora)) {
              futuros++;
            }
          }

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                color: Colors.white,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        const CircleAvatar(
                          radius: 27,
                          backgroundColor: Color(0xFFF2E3DA),
                          child: Icon(Icons.person, color: bordo, size: 30),
                        ),
                        const SizedBox(width: 12),
                        Expanded(child: Text(nome, style: const TextStyle(
                          fontSize: 20, fontWeight: FontWeight.bold, color: bordo,
                        ))),
                      ]),
                      const Divider(height: 24),
                      if (telefone.isNotEmpty) Text('Telefone: ${formatarTelefone(telefone)}'),
                      if (email.isNotEmpty) Text('E-mail: $email'),
                      if (cpf.isNotEmpty) Text('CPF: $cpf'),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                color: Colors.white,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Resumo de atendimentos', style: TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 17, color: bordo,
                    )),
                    const SizedBox(height: 14),
                    Row(children: [
                      _ResumoHistorico(valor: concluidos, legenda: 'Concluídos'),
                      _ResumoHistorico(valor: cancelados, legenda: 'Cancelados'),
                      _ResumoHistorico(valor: futuros, legenda: 'Futuros'),
                    ]),
                  ]),
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(4, 18, 4, 8),
                child: Text('Histórico de procedimentos', style: TextStyle(
                  fontSize: 18, fontWeight: FontWeight.bold, color: bordo,
                )),
              ),
              if (agendamentos.isEmpty)
                const Card(color: Colors.white, child: Padding(
                  padding: EdgeInsets.all(18),
                  child: Text('Esta cliente ainda não possui agendamentos.'),
                )),
              for (final doc in agendamentos)
                _CartaoHistoricoAgendamento(dados: doc.data()),
              const Padding(
                padding: EdgeInsets.fromLTRB(4, 18, 4, 8),
                child: Text('Remarcações', style: TextStyle(
                  fontSize: 18, fontWeight: FontWeight.bold, color: bordo,
                )),
              ),
              StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: FirebaseFirestore.instance
                    .collection('solicitacoes_remarcacao')
                    .where('uid', isEqualTo: widget.clienteId)
                    .snapshots(),
                builder: (context, remarcacoes) {
                  if (remarcacoes.hasError) {
                    return const Text('Não foi possível carregar as remarcações.');
                  }
                  final itens = remarcacoes.data?.docs ?? [];
                  if (itens.isEmpty) {
                    return const Card(color: Colors.white, child: Padding(
                      padding: EdgeInsets.all(16), child: Text('Nenhuma solicitação de remarcação.'),
                    ));
                  }
                  return Column(children: [
                    for (final item in itens)
                      Card(color: Colors.white, child: ListTile(
                        leading: const Icon(Icons.event_repeat, color: bordo),
                        title: Text(item.data()['servico'] as String? ?? 'Procedimento'),
                        subtitle: Text('Solicitação: ${item.data()['status'] ?? '—'}'),
                        trailing: item.data()['dataHoraSolicitada'] is Timestamp
                            ? Text(fmt((item.data()['dataHoraSolicitada'] as Timestamp).toDate()),
                            textAlign: TextAlign.end, style: const TextStyle(fontSize: 11))
                            : null,
                      )),
                  ]);
                },
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(4, 18, 4, 8),
                child: Text('Observações internas', style: TextStyle(
                  fontSize: 18, fontWeight: FontWeight.bold, color: bordo,
                )),
              ),
              StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                stream: FirebaseFirestore.instance
                    .collection('observacoes_clientes')
                    .doc(widget.clienteId)
                    .snapshots(),
                builder: (context, obs) {
                  if (!carregouObservacoes && obs.hasData) {
                    observacoesController.text = obs.data?.data()?['observacoes'] as String? ?? '';
                    carregouObservacoes = true;
                  }
                  return Card(
                    color: Colors.white,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(children: [
                        TextField(
                          controller: observacoesController,
                          minLines: 3,
                          maxLines: 6,
                          decoration: const InputDecoration(
                            hintText: 'Anotações visíveis somente para a administração...',
                            border: OutlineInputBorder(),
                            alignLabelWithHint: true,
                          ),
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: salvandoObservacoes ? null : salvarObservacoes,
                            icon: salvandoObservacoes
                                ? const SizedBox(width: 18, height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2))
                                : const Icon(Icons.save_outlined),
                            label: const Text('Salvar observações'),
                            style: FilledButton.styleFrom(backgroundColor: bordo),
                          ),
                        ),
                      ]),
                    ),
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ResumoHistorico extends StatelessWidget {
  const _ResumoHistorico({required this.valor, required this.legenda});
  final int valor;
  final String legenda;
  @override
  Widget build(BuildContext context) => Expanded(child: Column(children: [
    Text('$valor', style: const TextStyle(fontSize: 25, fontWeight: FontWeight.bold, color: Color(0xFF49000E))),
    Text(legenda, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11)),
  ]));
}

class _CartaoHistoricoAgendamento extends StatelessWidget {
  const _CartaoHistoricoAgendamento({required this.dados});
  final Map<String, dynamic> dados;
  @override
  Widget build(BuildContext context) {
    final status = dados['status'] as String? ?? '';
    final data = dados['dataHora'];
    final dataPassada = data is Timestamp && data.toDate().isBefore(DateTime.now());
    final cancelado = status == 'cancelado';
    final concluido = status == 'confirmado' && dataPassada;
    final legenda = cancelado ? 'Cancelado' : concluido ? 'Concluído' : status == 'aguardando_pagamento' ? 'Aguardando pagamento' : 'Agendado';
    final cor = cancelado ? Colors.red : concluido ? Colors.green : Colors.orange;
    final valor = (dados['valorTotal'] as num?)?.toDouble();
    return Card(
      color: Colors.white,
      child: ListTile(
        leading: Icon(cancelado ? Icons.event_busy : concluido ? Icons.check_circle : Icons.event, color: cor),
        title: Text(dados['servico'] as String? ?? 'Procedimento', style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF49000E))),
        subtitle: Text(data is Timestamp ? fmt(data.toDate()) : 'Data não informada'),
        trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(legenda, style: TextStyle(color: cor, fontSize: 11, fontWeight: FontWeight.w600)),
          if (valor != null) Text(brl(valor), style: const TextStyle(fontSize: 11)),
        ]),
      ),
    );
  }
}

// O diálogo mantém seus próprios controllers. Eles só são descartados
// quando a rota do diálogo termina de sair da árvore de widgets.
class _ServicoDialog extends StatefulWidget {
  const _ServicoDialog({required this.dadosIniciais});

  final Map<String, dynamic> dadosIniciais;

  @override
  State<_ServicoDialog> createState() => _ServicoDialogState();
}

class _ServicoDialogState extends State<_ServicoDialog> {
  late final TextEditingController nome;
  late final TextEditingController minutos;
  late final TextEditingController preco;
  final formKey = GlobalKey<FormState>();
  late String categoriaSelecionada;

  @override
  void initState() {
    super.initState();
    final dados = widget.dadosIniciais;
    nome = TextEditingController(text: dados['nome'] as String? ?? '');
    minutos = TextEditingController(
      text: (dados['minutos'] ?? '').toString(),
    );
    preco = TextEditingController(
      text: (dados['preco'] ?? '').toString().replaceAll('.', ','),
    );
    categoriaSelecionada =
    dados['categoria'] == 'Lábios' ? 'Lábios' : 'Sobrancelhas';
  }

  @override
  void dispose() {
    nome.dispose();
    minutos.dispose();
    preco.dispose();
    super.dispose();
  }

  void salvar() {
    if (!formKey.currentState!.validate()) return;

    Navigator.of(context).pop(<String, dynamic>{
      'nome': nome.text.trim(),
      'categoria': categoriaSelecionada,
      'minutos': int.parse(minutos.text.trim()),
      'preco': double.parse(preco.text.trim().replaceAll(',', '.')),
    });
  }

  @override
  Widget build(BuildContext context) {
    final editando = widget.dadosIniciais.isNotEmpty;

    return AlertDialog(
      title: Text(editando ? 'Editar serviço' : 'Novo serviço'),
      content: Form(
        key: formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: nome,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Nome do serviço',
                ),
                validator: (v) =>
                v == null || v.trim().isEmpty ? 'Informe o nome' : null,
              ),
              DropdownButtonFormField<String>(
                initialValue: categoriaSelecionada,
                decoration: const InputDecoration(labelText: 'Categoria'),
                items: const [
                  DropdownMenuItem(
                    value: 'Sobrancelhas',
                    child: Text('Sobrancelhas'),
                  ),
                  DropdownMenuItem(
                    value: 'Lábios',
                    child: Text('Lábios'),
                  ),
                ],
                onChanged: (valor) {
                  if (valor != null) {
                    setState(() => categoriaSelecionada = valor);
                  }
                },
              ),
              TextFormField(
                controller: minutos,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Duração em minutos',
                ),
                validator: (v) {
                  final valor = int.tryParse(v ?? '');
                  return valor == null || valor <= 0
                      ? 'Informe uma duração válida'
                      : null;
                },
              ),
              TextFormField(
                controller: preco,
                keyboardType:
                const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Preço (R\$)'),
                validator: (v) {
                  final valor = double.tryParse(
                    (v ?? '').replaceAll(',', '.'),
                  );
                  return valor == null || valor <= 0
                      ? 'Informe um preço válido'
                      : null;
                },
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: salvar,
          child: const Text('Salvar'),
        ),
      ],
    );
  }
}

// ---------- Gerenciamento de serviços (administrador) ----------
class AdminServicesPage extends StatelessWidget {
  const AdminServicesPage({super.key});
  static const bordo = Color(0xFF49000E);

  Future<void> _importarServicosIniciais(BuildContext context) async {
    final banco = FirebaseFirestore.instance;
    final batch = banco.batch();
    const iniciais = [
      {'id': 'sobrancelhas_fio_a_fio', 'nome': 'Sobrancelhas fio a fio', 'minutos': 120, 'preco': 650.0, 'categoria': 'Sobrancelhas'},
      {'id': 'retoque_ate_60_dias', 'nome': 'Retoque (até 60 dias)', 'minutos': 60, 'preco': 200.0, 'categoria': 'Sobrancelhas'},
      {'id': 'micropigmentacao_labial', 'nome': 'Micropigmentação labial', 'minutos': 150, 'preco': 800.0, 'categoria': 'Lábios'},
    ];
    for (final item in iniciais) {
      final id = item['id'] as String;
      final dados = Map<String, dynamic>.from(item)..remove('id');
      dados['ativo'] = true;
      dados['criadoEm'] = FieldValue.serverTimestamp();
      batch.set(banco.collection('servicos').doc(id), dados, SetOptions(merge: true));
    }
    try {
      await batch.commit();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Serviços iniciais cadastrados!')));
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Não foi possível cadastrar. Confira as regras do Firestore.')));
      }
    }
  }

  Future<void> _editarServico(
      BuildContext context, {
        DocumentSnapshot<Map<String, dynamic>>? documento,
      }) async {
    final dados = documento?.data() ?? {};

    final dadosNovos = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _ServicoDialog(dadosIniciais: dados),
    );

    if (dadosNovos == null || !context.mounted) return;

    dadosNovos['ativo'] = dados['ativo'] as bool? ?? true;
    dadosNovos['atualizadoEm'] = FieldValue.serverTimestamp();

    try {
      if (documento == null) {
        dadosNovos['criadoEm'] = FieldValue.serverTimestamp();
        await FirebaseFirestore.instance
            .collection('servicos')
            .add(dadosNovos);
      } else {
        await documento.reference.update(dadosNovos);
      }

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Serviço salvo com sucesso!')),
        );
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Não foi possível salvar o serviço. Confira as regras do Firestore.',
            ),
          ),
        );
      }
    }
  }

  Future<void> _alterarAtivo(BuildContext context, DocumentSnapshot<Map<String, dynamic>> doc, bool ativo) async {
    try {
      await doc.reference.update({'ativo': ativo, 'atualizadoEm': FieldValue.serverTimestamp()});
    } catch (_) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Não foi possível alterar o status do serviço.')));
    }
  }

  Future<void> _excluirServico(BuildContext context, DocumentSnapshot<Map<String, dynamic>> doc) async {
    final nome = doc.data()?['nome'] as String? ?? 'este serviço';
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Excluir serviço?'),
        content: Text(
          'Tem certeza de que deseja excluir "$nome"? Ele deixará de aparecer para novos agendamentos. Os agendamentos já realizados serão mantidos.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Excluir'),
          ),
        ],
      ),
    );

    if (confirmar != true) return;
    try {
      await doc.reference.delete();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Serviço excluído com sucesso!')),
        );
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Não foi possível excluir o serviço. Confira as regras do Firestore.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('servicos').snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) return const Center(child: Text('Não foi possível carregar os serviços.'));
        if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator(color: bordo));
        final docs = snapshot.data?.docs.toList() ?? [];
        docs.sort((a, b) => (a.data()['nome'] as String? ?? '').compareTo(b.data()['nome'] as String? ?? ''));
        return Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Row(children: [
              const Expanded(child: Text('Gerenciar serviços', style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold, color: bordo))),
              FilledButton.icon(onPressed: () => _editarServico(context), icon: const Icon(Icons.add), label: const Text('Novo')),
            ]),
          ),
          Expanded(child: docs.isEmpty
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Ainda não há serviços no banco de dados.', textAlign: TextAlign.center),
            const SizedBox(height: 12),
            OutlinedButton.icon(onPressed: () => _importarServicosIniciais(context), icon: const Icon(Icons.download), label: const Text('Cadastrar os 3 serviços atuais')),
          ])))
              : ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            itemCount: docs.length,
            itemBuilder: (context, index) {
              final doc = docs[index];
              final dados = doc.data();
              final ativo = dados['ativo'] as bool? ?? false;
              final preco = dados['preco'];
              final minutos = dados['minutos'];
              return Card(
                color: Colors.white,
                child: ListTile(
                  title: Text(dados['nome'] as String? ?? 'Serviço', style: TextStyle(fontWeight: FontWeight.w600, color: ativo ? Colors.black : Colors.grey)),
                  subtitle: Text('${dados['categoria'] ?? 'Sem categoria'} • ${minutos ?? '--'} min • ${preco is num ? brl(preco.toDouble()) : '--'}\n${ativo ? 'Ativo' : 'Desativado'}'),
                  isThreeLine: true,
                  trailing: PopupMenuButton<String>(
                    onSelected: (acao) {
                      if (acao == 'editar') _editarServico(context, documento: doc);
                      if (acao == 'ativar') _alterarAtivo(context, doc, true);
                      if (acao == 'desativar') _alterarAtivo(context, doc, false);
                      if (acao == 'excluir') _excluirServico(context, doc);
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(value: 'editar', child: Text('Editar')),
                      PopupMenuItem(value: ativo ? 'desativar' : 'ativar', child: Text(ativo ? 'Desativar' : 'Ativar')),
                      const PopupMenuItem(
                        value: 'excluir',
                        child: Row(
                          children: [
                            Icon(Icons.delete_outline, color: Colors.red),
                            SizedBox(width: 8),
                            Text('Excluir', style: TextStyle(color: Colors.red)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          )),
        ]);
      },
    );
  }
}

// ---------- Perfil da micropigmentadora ----------
class ProfilePage extends StatelessWidget {
  final VoidCallback onAgendar;
  const ProfilePage({super.key, required this.onAgendar});

  static const bordo = Color(0xFF49000E);
  static const fundo = Color(0xFFFAF5F1);

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        const Text(
          'Studio Kell Napoleão',
          style: TextStyle(
            color: bordo,
            fontSize: 24,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 6),
        const Text('Realce sua beleza natural.'),
        const SizedBox(height: 18),
        ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final bool isMobile = constraints.maxWidth < 600;

              final Widget apresentacao = Padding(
                padding: const EdgeInsets.all(14),
                child: SizedBox(
                  width: isMobile ? double.infinity : constraints.maxWidth * 0.54,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Kell Napoleão',
                        style: TextStyle(
                          color: bordo,
                          fontSize: 21,
                          fontWeight: FontWeight.bold,
                          height: 1.1,
                        ),
                      ),
                      const SizedBox(height: 5),
                      const Text(
                        'Micropigmentadora',
                        style: TextStyle(
                          color: bordo,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Atuo na área da beleza desde 2020, como especialista em micropigmentação de sobrancelhas e lábios. Ao longo da minha trajetória, realizei mais de +1000 procedimentos e formei mais de 100 alunas, sempre prezando pela naturalidade, pela segurança e pelo respeito às características de cada cliente.',
                        style: TextStyle(
                          color: bordo,
                          fontSize: 13,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: onAgendar,
                        style: FilledButton.styleFrom(
                          backgroundColor: bordo,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 10,
                          ),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.calendar_month_outlined, size: 17),
                            SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                'Agendar horário',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );

              final Widget imagem = Image.asset(
                'assets/banner_inicio.jpg',
                width: isMobile ? double.infinity : null,
                fit: BoxFit.contain,
                alignment: isMobile ? Alignment.center : Alignment.centerRight,
              );

              if (isMobile) {
                return Container(
                  color: fundo,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      apresentacao,
                      imagem,
                    ],
                  ),
                );
              }

              return Stack(
                children: [
                  const Positioned.fill(
                    child: ColoredBox(color: Color(0xFFFAF5F1)),
                  ),
                  Positioned.fill(child: imagem),
                  apresentacao,
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 24),

// Serviços cadastrados e ativos no painel administrativo.
        const Text(
          'Nossos serviços',
          style: TextStyle(
            color: bordo,
            fontSize: 21,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 10),
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance
              .collection('servicos')
              .where('ativo', isEqualTo: true)
              .snapshots(),
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'Não foi possível carregar os serviços. Tente novamente mais tarde.',
                  ),
                ),
              );
            }

            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Padding(
                padding: EdgeInsets.all(24),
                child: Center(
                  child: CircularProgressIndicator(color: bordo),
                ),
              );
            }

            final servicos = snapshot.data?.docs
                .map(Service.fromDocument)
                .toList() ??
                [];
            servicos.sort(
                  (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
            );

            if (servicos.isEmpty) {
              return const Card(
                color: Colors.white,
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'No momento, não há serviços disponíveis para agendamento.',
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }

            return Column(
              children: [
                for (final servico in servicos)
                  Card(
                    color: Colors.white,
                    margin: const EdgeInsets.only(bottom: 10),
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      leading: const CircleAvatar(
                        backgroundColor: Color(0xFFF2E3DA),
                        child: Icon(
                          Icons.spa_outlined,
                          color: bordo,
                        ),
                      ),
                      title: Text(
                        servico.name,
                        style: const TextStyle(
                          color: bordo,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Padding(
                        padding: const EdgeInsets.only(top: 5),
                        child: Text(
                          '${servico.category} • ${servico.minutes} min',
                        ),
                      ),
                      trailing: Text(
                        brl(servico.price),
                        style: const TextStyle(
                          color: bordo,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 14),
        const Text(
          'Localização',
          style: TextStyle(
            color: bordo,
            fontSize: 21,
            fontWeight: FontWeight.bold,
          ),
        ),
        const ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.location_on_outlined, color: bordo),
          title: Text('São José Operário'),
        ),
      ],
    );
  }
}

// ---------- Escolha de serviço, data e horário ----------
class BookPage extends StatefulWidget {
  final VoidCallback onBooked;
  const BookPage({super.key, required this.onBooked});
  @override
  State<BookPage> createState() => _BookPageState();
}

class _BookPageState extends State<BookPage> {
  String? serviceId;
  DateTime date = DateTime.now().add(const Duration(days: 1));
  DateTime? slot;

  List<DateTime> get slots => [
    for (var h = 9; h <= 17; h++)
      if (h != 12) DateTime(date.year, date.month, date.day, h)
  ];

  Future<void> pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: date,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 90)),
      selectableDayPredicate: (d) => d.weekday != DateTime.sunday,
    );
    if (d != null) {
      setState(() {
        date = d;
        slot = null;
      });
    }
  }
  Future<void> next(Service service) async {
    if (slot == null) return;
    final ok = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => PaymentPage(service: service, when: slot!),
      ),
    );
    if (ok == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Solicitação de agendamento enviada.')),
      );
      widget.onBooked();
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('servicos')
          .where('ativo', isEqualTo: true)
          .snapshots(),
      builder: (context, servicosSnapshot) {
        if (servicosSnapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator(color: Color(0xFF49000E)));
        }
        if (servicosSnapshot.hasError) {
          return const Center(child: Text('Não foi possível carregar os serviços.'));
        }
        final servicos = (servicosSnapshot.data?.docs ?? [])
            .map(Service.fromDocument).toList();
        servicos.sort((a, b) => a.name.compareTo(b.name));
        if (servicos.isEmpty) {
          return const Center(child: Padding(
            padding: EdgeInsets.all(24),
            child: Text('No momento não há serviços disponíveis para agendamento.', textAlign: TextAlign.center),
          ));
        }
        final encontrados = servicos.where((s) => s.id == serviceId).toList();
        final selecionado = encontrados.isNotEmpty ? encontrados.first : servicos.first;
        final dataSelecionada = chaveData(date);

        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance
              .collection('bloqueios')
              .where('data', isEqualTo: dataSelecionada)
              .snapshots(),
          builder: (context, bloqueiosSnapshot) {
            if (bloqueiosSnapshot.hasError) {
              return const Center(child: Text('Não foi possível carregar a disponibilidade.'));
            }
            final bloqueios = bloqueiosSnapshot.data?.docs ?? [];
            final diaBloqueado = bloqueios.any((doc) => doc.data()['tipo'] == 'dia');
            final horasBloqueadas = bloqueios
                .where((doc) => doc.data()['tipo'] == 'hora')
                .map((doc) => doc.data()['hora'] as String?)
                .whereType<String>().toSet();

            return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: FirebaseFirestore.instance
                  .collection('horarios')
                  .where('data', isEqualTo: dataSelecionada)
                  .snapshots(),
              builder: (context, horariosSnapshot) {
                if (horariosSnapshot.hasError) {
                  return const Center(child: Text('Não foi possível carregar os horários.'));
                }
                final ocupados = horariosSnapshot.data?.docs
                    .map((doc) => doc.data()['hora'] as String?)
                    .whereType<String>().toSet() ?? <String>{};

                return ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    DropdownButtonFormField<Service>(
                      initialValue: selecionado,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Serviço', border: OutlineInputBorder()),
                      items: [
                        for (final s in servicos)
                          DropdownMenuItem(value: s, child: Text('${s.name} • ${brl(s.price)}', overflow: TextOverflow.ellipsis)),
                      ],
                      onChanged: (s) => setState(() {
                        serviceId = s?.id;
                        slot = null;
                      }),
                    ),
                    const SizedBox(height: 8),
                    Text('${selecionado.minutes} minutos de duração', style: const TextStyle(color: Colors.black54)),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: pickDate,
                      icon: const Icon(Icons.calendar_month),
                      label: Text('${two(date.day)}/${two(date.month)}/${date.year}'),
                    ),
                    const SizedBox(height: 16),
                    const Text('Horários disponíveis', style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    if (bloqueiosSnapshot.connectionState == ConnectionState.waiting)
                      const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator()))
                    else if (diaBloqueado)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 18),
                        child: Text('Não há atendimento disponível nesta data.', style: TextStyle(color: Colors.redAccent)),
                      )
                    else if (horariosSnapshot.connectionState == ConnectionState.waiting)
                        const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator()))
                      else
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final horario in slots)
                              ChoiceChip(
                                label: Text('${two(horario.hour)}:00'),
                                selected: slot == horario,
                                onSelected: (ocupados.contains('${two(horario.hour)}:00') ||
                                    horasBloqueadas.contains('${two(horario.hour)}:00'))
                                    ? null : (_) => setState(() => slot = horario),
                              ),
                          ],
                        ),
                    const SizedBox(height: 20),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF2E3DA),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFE4D1C7)),
                      ),
                      child: const Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.access_time, color: Color(0xFF49000E), size: 21),
                          SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Atenção ao horário. Pedimos pontualidade. '
                              'A tolerância máxima para atrasos é de 20 minutos.',
                              style: TextStyle(
                                color: Color(0xFF49000E),
                                height: 1.4,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: slot == null || diaBloqueado ? null : () => next(selecionado),
                      child: const Text('Continuar para pagamento'),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }
}

// ---------- Pagamento via Pix Asaas (sinal de 50%) ----------
class PaymentPage extends StatefulWidget {
  final Service service;
  final DateTime when;
  final String? existingAgendamentoId;
  const PaymentPage({super.key, required this.service, required this.when, this.existingAgendamentoId});

  @override
  State<PaymentPage> createState() => _PaymentPageState();
}

class _PaymentPageState extends State<PaymentPage> {
  static const String workerUrl = 'https://kn-pagamentos.kevinitalo.workers.dev';
  bool salvando = false;
  String? erro;
  String? agendamentoId;
  String? pagamentoId;
  String? pixPayload;
  String? qrBase64;
  String? expiracao;

  @override
  void initState() {
    super.initState();
    agendamentoId = widget.existingAgendamentoId;

    if (agendamentoId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _recuperarPixExistente();
      });
    }
  }

  Future<void> _recuperarPixExistente() async {
    if (agendamentoId == null || !mounted) return;

    try {
      final doc = await FirebaseFirestore.instance
          .collection('agendamentos')
          .doc(agendamentoId)
          .get();

      if (!mounted || !doc.exists) return;

      final status = doc.data()?['status'];

      // Só recupera o Pix se o pagamento ainda estiver pendente.
      if (status == 'aguardando_pagamento') {
        await gerarPix();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          erro = 'Não foi possível recuperar o Pix. Tente novamente.';
        });
      }
    }
  }

  double get deposit => double.parse((widget.service.price * 0.5).toStringAsFixed(2));

  Future<Map<String, dynamic>> _chamarWorker({
    required String caminho,
    required Map<String, dynamic> dados,
  }) async {
    final usuario = FirebaseAuth.instance.currentUser;
    if (usuario == null) throw Exception('Sua sessão expirou. Entre novamente.');
    final token = await usuario.getIdToken();
    final cliente = HttpClient();
    try {
      final requisicao = await cliente.postUrl(Uri.parse('$workerUrl$caminho'));
      requisicao.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      requisicao.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      requisicao.write(jsonEncode(dados));
      final resposta = await requisicao.close();
      final texto = await resposta.transform(utf8.decoder).join();
      Map<String, dynamic> resultado;
      try {
        resultado = jsonDecode(texto) as Map<String, dynamic>;
      } catch (_) {
        throw Exception('O servidor de pagamento retornou uma resposta inválida.');
      }
      if (resposta.statusCode < 200 || resposta.statusCode >= 300 || resultado['ok'] != true) {
        throw Exception(resultado['error']?.toString() ?? 'Não foi possível gerar o Pix.');
      }
      return resultado;
    } finally {
      cliente.close(force: true);
    }
  }

  Future<void> _reservarHorario() async {
    final usuario = FirebaseAuth.instance.currentUser;
    if (usuario == null) throw StateError('Sua sessão expirou. Entre novamente.');
    final banco = FirebaseFirestore.instance;
    final quantidadeHoras = (widget.service.minutes / 60).ceil();
    final referenciasHorarios = List.generate(
      quantidadeHoras,
          (indice) => banco.collection('horarios').doc(
        chaveHorario(widget.when.add(Duration(hours: indice))),
      ),
    );
    final referenciaAgendamento = banco.collection('agendamentos').doc();

    await banco.runTransaction((transacao) async {
      final horariosExistentes = <DocumentSnapshot<Map<String, dynamic>>>[];
      final reservasRemarcacao = <DocumentSnapshot<Map<String, dynamic>>>[];
      final bloqueiosExistentes = <DocumentSnapshot<Map<String, dynamic>>>[];
      final referenciaDia = banco.collection('bloqueios').doc('dia_${chaveData(widget.when)}');
      final referenciasBloqueiosHora = List.generate(
        quantidadeHoras,
            (indice) => banco.collection('bloqueios').doc(
          'hora_${chaveData(widget.when)}_${two(widget.when.add(Duration(hours: indice)).hour)}',
        ),
      );
      bloqueiosExistentes.add(await transacao.get(referenciaDia));
      for (final referencia in referenciasBloqueiosHora) {
        bloqueiosExistentes.add(await transacao.get(referencia));
      }
      for (final referencia in referenciasHorarios) {
        horariosExistentes.add(await transacao.get(referencia));
      }
      for (final referencia in referenciasHorarios) {
        reservasRemarcacao.add(await transacao.get(
          banco.collection('reservas_remarcacao').doc(referencia.id),
        ));
      }
      if (bloqueiosExistentes.any((d) => d.exists)) {
        throw StateError('Este dia ou horário está bloqueado. Escolha outro.');
      }
      if (horariosExistentes.any((d) => d.exists)) {
        throw StateError('Este horário acabou de ser reservado. Escolha outro.');
      }
      if (reservasRemarcacao.any((d) => d.exists)) {
        throw StateError('Este horário está reservado temporariamente para uma remarcação. Escolha outro.');
      }
      for (var i = 0; i < referenciasHorarios.length; i++) {
        final horario = widget.when.add(Duration(hours: i));
        transacao.set(referenciasHorarios[i], {
          'data': chaveData(horario),
          'hora': '${two(horario.hour)}:00',
          'agendamentoId': referenciaAgendamento.id,
          'criadoEm': FieldValue.serverTimestamp(),
        });
      }
      transacao.set(referenciaAgendamento, {
        'uid': usuario.uid,
        'servico': widget.service.name,
        'duracaoMinutos': widget.service.minutes,
        'valorTotal': widget.service.price,
        'valorSinal': deposit,
        'dataHora': Timestamp.fromDate(widget.when),
        'status': 'aguardando_pagamento',
        'pixCriadoEm': FieldValue.serverTimestamp(),
        'pagamentoExpiraEm': Timestamp.fromDate(
          DateTime.now().add(const Duration(minutes: 30)),
        ),
        'criadoEm': FieldValue.serverTimestamp(),
      });
    });
    agendamentoId = referenciaAgendamento.id;
  }

  Future<void> gerarPix() async {
    if (salvando) return;
    setState(() { salvando = true; erro = null; });
    try {
      if (agendamentoId == null) await _reservarHorario();
      final resultado = await _chamarWorker(
        caminho: '/criar-pix',
        dados: {'agendamentoId': agendamentoId},
      );
      if (!mounted) return;
      setState(() {
        pagamentoId = resultado['paymentId']?.toString();
        pixPayload = resultado['payload']?.toString();
        qrBase64 = resultado['encodedImage']?.toString();
        expiracao = resultado['expirationDate']?.toString();
      });
    } on StateError catch (e) {
      if (mounted) setState(() => erro = e.message);
    } on FirebaseException catch (e) {
      if (mounted) {
        setState(() => erro = e.code == 'permission-denied'
            ? 'O Firestore bloqueou a reserva. Confira as regras de segurança.'
            : 'Não foi possível reservar o horário. Tente novamente.');
      }
    } catch (e) {
      if (mounted) setState(() => erro = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => salvando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final conteudo = List<Widget>.of([
      Card(child: ListTile(
        title: Text(widget.service.name),
        subtitle: Text(fmt(widget.when)),
        trailing: Text(brl(widget.service.price)),
      )),
      const SizedBox(height: 12),
      Text('Sinal de 50%: ${brl(deposit)}',
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
      Text('Restante de 50%: ${brl(widget.service.price - deposit)}'),
      const Text('O pagamento do sinal confirma e garante a reserva do seu horário. O valor restante será informado pela Kell e deverá ser pago no dia da realização do procedimento. ATENÇÃO: O valor do sinal não é reembolsável em caso de cancelamento ou atraso que impossibilite a realização do procedimento.'),
      const SizedBox(height: 18),
    ]);

    if (agendamentoId != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Pagamento Pix')),
        body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance.collection('agendamentos').doc(agendamentoId).snapshots(),
          builder: (context, snapshot) {
            final status = snapshot.data?.data()?['status'];
            if (status == 'cancelado') {
              return ListView(padding: const EdgeInsets.all(16), children: [
                ...conteudo,
                const Icon(Icons.event_busy, color: Colors.red, size: 88),
                const Text('Prazo de pagamento encerrado', textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                const Text('O sinal Pix não foi identificado em até 30 minutos. Esta reserva foi cancelada e o horário voltou a ficar disponível.', textAlign: TextAlign.center),
                const SizedBox(height: 16),
                FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Entendi')),
              ]);
            }
            if (status == 'confirmado') {
              return ListView(padding: const EdgeInsets.all(16), children: [
                ...conteudo,
                const Icon(Icons.check_circle, color: Colors.green, size: 88),
                const Text('Pagamento confirmado!', textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                const Text('Seu horário está confirmado. Você pode voltar para Meus horários.', textAlign: TextAlign.center),
                const SizedBox(height: 16),
                FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Concluir')),
              ]);
            }
            return ListView(padding: const EdgeInsets.all(16), children: [
              ...conteudo,
              if (qrBase64 != null && pixPayload != null) ...[
                const Text('Escaneie o QR Code ou copie o código Pix:', textAlign: TextAlign.center),
                const SizedBox(height: 12),
                Center(child: Image.memory(base64Decode(qrBase64!.replaceFirst(RegExp(r'^data:image/[^;]+;base64,'), '')), width: 230, height: 230)),
                const SizedBox(height: 12),
                SelectableText(pixPayload!, textAlign: TextAlign.center),
                OutlinedButton.icon(
                    onPressed: () => Clipboard.setData(ClipboardData(text: pixPayload!)),
                    icon: const Icon(Icons.copy), label: const Text('Copiar Pix Copia e Cola')),
                if (expiracao != null) Text('Válido até: $expiracao', textAlign: TextAlign.center),
                if (pagamentoId != null) Text('Código da cobrança: $pagamentoId', textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 11, color: Colors.black54)),
                const SizedBox(height: 12),
                const Text('Aguardando a confirmação automática. Esta tela será atualizada assim que o pagamento for confirmado. Caso a confirmação não ocorra em até 30 minutos, a reserva será cancelada e o horário reservado será liberado.', textAlign: TextAlign.center),
              ] else ...[
                const Text('O horário está reservado temporariamente enquanto geramos a cobrança Pix.', textAlign: TextAlign.center),
              ],
              if (erro != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(erro!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
              const SizedBox(height: 12),
              FilledButton(onPressed: salvando ? null : gerarPix, child: salvando
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : Text(qrBase64 == null ? 'Gerar cobrança Pix' : 'Gerar Pix novamente')),
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Voltar depois')),
            ]);
          },
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Pagamento Pix')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        ...conteudo,
        if (erro != null) Text(erro!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        FilledButton(onPressed: salvando ? null : gerarPix, child: salvando
            ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
            : const Text('Reservar horário e gerar Pix')),
      ]),
    );
  }
}

// ---------- Serviço de remarcação ----------
class RemarcacaoService {
  static final banco = FirebaseFirestore.instance;

  static List<DateTime> _horas(DateTime inicio, int duracao) {
    final quantidade = (duracao / 60).ceil();
    return List.generate(quantidade, (i) => inicio.add(Duration(hours: i)));
  }

  static List<DocumentReference<Map<String, dynamic>>> _refs(
      String colecao, DateTime inicio, int duracao,
      ) => _horas(inicio, duracao)
      .map((d) => banco.collection(colecao).doc(chaveHorario(d)))
      .toList();

  static List<DocumentReference<Map<String, dynamic>>> _bloqueios(
      DateTime inicio, int duracao,
      ) {
    final refs = <DocumentReference<Map<String, dynamic>>>[
      banco.collection('bloqueios').doc('dia_${chaveData(inicio)}'),
    ];
    for (final d in _horas(inicio, duracao)) {
      refs.add(banco.collection('bloqueios').doc(
        'hora_${chaveData(d)}_${two(d.hour)}',
      ));
    }
    return refs;
  }

  static Future<void> solicitar({
    required String agendamentoId,
    required Map<String, dynamic> dados,
    required DateTime novaData,
    required String uid,
  }) async {
    final duracao = (dados['duracaoMinutos'] as num?)?.toInt() ?? 60;
    final req = banco.collection('solicitacoes_remarcacao').doc();
    final refsHold = _refs('reservas_remarcacao', novaData, duracao);
    final refsOcupados = _refs('horarios', novaData, duracao);
    final refsBloqueio = _bloqueios(novaData, duracao);
    final refAgendamento = banco.collection('agendamentos').doc(agendamentoId);
    final refNotificacao = banco.collection('notificacoes').doc();

    final pendentes = await banco.collection('solicitacoes_remarcacao')
        .where('uid', isEqualTo: uid)
        .where('agendamentoId', isEqualTo: agendamentoId)
        .where('status', whereIn: ['aguardando_admin', 'aguardando_cliente'])
        .limit(1).get();
    if (pendentes.docs.isNotEmpty) {
      throw StateError('Este agendamento já possui uma solicitação em andamento.');
    }

    await banco.runTransaction((tx) async {
      final ag = await tx.get(refAgendamento);
      final ocupados = <DocumentSnapshot<Map<String, dynamic>>>[];
      final holds = <DocumentSnapshot<Map<String, dynamic>>>[];
      final bloqueios = <DocumentSnapshot<Map<String, dynamic>>>[];
      for (final r in refsOcupados) { ocupados.add(await tx.get(r)); }
      for (final r in refsHold) { holds.add(await tx.get(r)); }
      for (final r in refsBloqueio) { bloqueios.add(await tx.get(r)); }

      if (!ag.exists || ag.data()?['uid'] != uid || ag.data()?['status'] != 'confirmado') {
        throw StateError('Este agendamento não está disponível para remarcação.');
      }
      if (bloqueios.any((d) => d.exists)) {
        throw StateError('A data ou o horário escolhido está bloqueado.');
      }
      if (ocupados.any((d) => d.exists)) {
        throw StateError('Este horário já está ocupado. Escolha outro.');
      }
      if (holds.any((d) => d.exists)) {
        throw StateError('Este horário está reservado temporariamente. Escolha outro.');
      }

      tx.set(req, {
        'uid': uid,
        'agendamentoId': agendamentoId,
        'servico': dados['servico'] ?? 'Serviço',
        'dataHoraAtual': ag.data()!['dataHora'],
        'dataHoraSolicitada': Timestamp.fromDate(novaData),
        'duracaoMinutos': duracao,
        'status': 'aguardando_admin',
        'criadoEm': FieldValue.serverTimestamp(),
        'atualizadoEm': FieldValue.serverTimestamp(),
      });
      for (var i = 0; i < refsHold.length; i++) {
        final d = novaData.add(Duration(hours: i));
        tx.set(refsHold[i], {
          'uid': uid,
          'agendamentoId': agendamentoId,
          'solicitacaoId': req.id,
          'data': chaveData(d),
          'hora': '${two(d.hour)}:00',
          'criadoEm': FieldValue.serverTimestamp(),
        });
      }
      tx.set(refNotificacao, {
        'destinatarioTipo': 'admin', 'destinatarioUid': '',
        'solicitacaoId': req.id,
        'titulo': 'Nova solicitação de remarcação',
        'mensagem': 'Um cliente solicitou remarcar ${dados['servico'] ?? 'um serviço'} para ${fmt(novaData)}.',
        'lida': false, 'criadoEm': FieldValue.serverTimestamp(),
      });
    });
  }

  static Future<void> _finalizar({
    required DocumentReference<Map<String, dynamic>> refSolicitacao,
    required Map<String, dynamic> solicitacao,
    required DateTime destino,
    required bool admin,
  }) async {
    final uid = solicitacao['uid'] as String;
    final agId = solicitacao['agendamentoId'] as String;
    final duracao = (solicitacao['duracaoMinutos'] as num?)?.toInt() ?? 60;
    final refAg = banco.collection('agendamentos').doc(agId);
    final oldDateValue = solicitacao['dataHoraAtual'];
    if (oldDateValue is! Timestamp) throw StateError('Data original inválida.');
    final oldDate = oldDateValue.toDate();
    final oldRefs = _refs('horarios', oldDate, duracao);
    final newRefs = _refs('reservas_remarcacao', destino, duracao);
    final destinoOcupadoRefs = _refs('horarios', destino, duracao);
    final bloqueios = _bloqueios(destino, duracao);
    final notif = banco.collection('notificacoes').doc();

    await banco.runTransaction((tx) async {
      final reqSnap = await tx.get(refSolicitacao);
      final agSnap = await tx.get(refAg);
      final oldSnaps = <DocumentSnapshot<Map<String, dynamic>>>[];
      final holdSnaps = <DocumentSnapshot<Map<String, dynamic>>>[];
      final destinoOcupadoSnaps = <DocumentSnapshot<Map<String, dynamic>>>[];
      final blockSnaps = <DocumentSnapshot<Map<String, dynamic>>>[];
      for (final r in oldRefs) { oldSnaps.add(await tx.get(r)); }
      for (final r in newRefs) { holdSnaps.add(await tx.get(r)); }
      for (final r in destinoOcupadoRefs) { destinoOcupadoSnaps.add(await tx.get(r)); }
      for (final r in bloqueios) { blockSnaps.add(await tx.get(r)); }

      if (!reqSnap.exists || !agSnap.exists) throw StateError('Solicitação ou agendamento não encontrado.');
      final statusEsperado = admin ? 'aguardando_admin' : 'aguardando_cliente';
      if (reqSnap.data()?['status'] != statusEsperado) throw StateError('Esta solicitação já foi processada.');
      if (agSnap.data()?['uid'] != uid) throw StateError('Agendamento não pertence ao cliente.');
      if (holdSnaps.any((d) => !d.exists || d.data()?['solicitacaoId'] != refSolicitacao.id)) {
        throw StateError('A reserva temporária expirou ou não está mais disponível.');
      }
      if (destinoOcupadoSnaps.any((d) => d.exists)) throw StateError('O horário escolhido já foi ocupado.');
      if (blockSnaps.any((d) => d.exists)) throw StateError('O horário escolhido foi bloqueado.');

      for (final r in oldRefs) { tx.delete(r); }
      for (var i = 0; i < newRefs.length; i++) {
        final d = destino.add(Duration(hours: i));
        final refHorario = banco.collection('horarios').doc(chaveHorario(d));
        tx.set(refHorario, {
          'data': chaveData(d), 'hora': '${two(d.hour)}:00',
          'agendamentoId': agId, 'criadoEm': FieldValue.serverTimestamp(),
        });
        tx.delete(newRefs[i]);
      }
      tx.update(refAg, {
        'dataHora': Timestamp.fromDate(destino),
        'ultimaRemarcacaoId': refSolicitacao.id,
        'atualizadoEm': FieldValue.serverTimestamp(),
      });
      tx.update(refSolicitacao, {
        'status': 'concluida', 'atualizadoEm': FieldValue.serverTimestamp(),
      });
      tx.set(notif, {
        'destinatarioTipo': admin ? 'cliente' : 'admin',
        'destinatarioUid': admin ? uid : '',
        'solicitacaoId': refSolicitacao.id,
        'titulo': 'Remarcação confirmada',
        'mensagem': 'O agendamento de ${solicitacao['servico'] ?? 'serviço'} foi remarcado para ${fmt(destino)}.',
        'lida': false, 'criadoEm': FieldValue.serverTimestamp(),
      });
    });
  }

  static Future<void> aceitarPedido(
      DocumentReference<Map<String, dynamic>> ref,
      Map<String, dynamic> dados,
      ) async {
    final ts = dados['dataHoraSolicitada'];
    if (ts is! Timestamp) throw StateError('Data solicitada inválida.');
    await _finalizar(refSolicitacao: ref, solicitacao: dados, destino: ts.toDate(), admin: true);
  }

  static Future<void> aceitarProposta(
      DocumentReference<Map<String, dynamic>> ref,
      Map<String, dynamic> dados,
      ) async {
    final ts = dados['dataHoraProposta'];
    if (ts is! Timestamp) throw StateError('Proposta inválida.');
    await _finalizar(refSolicitacao: ref, solicitacao: dados, destino: ts.toDate(), admin: false);
  }

  static Future<void> _liberar({
    required DocumentReference<Map<String, dynamic>> ref,
    required Map<String, dynamic> dados,
    required String novoStatus,
    required bool admin,
  }) async {
    final duracao = (dados['duracaoMinutos'] as num?)?.toInt() ?? 60;
    final ts = admin ? dados['dataHoraSolicitada'] : dados['dataHoraProposta'];
    if (ts is! Timestamp) throw StateError('Data da reserva temporária inválida.');
    final destino = ts.toDate();
    final holds = _refs('reservas_remarcacao', destino, duracao);
    final notif = banco.collection('notificacoes').doc();
    await banco.runTransaction((tx) async {
      final req = await tx.get(ref);
      final snaps = <DocumentSnapshot<Map<String, dynamic>>>[];
      for (final r in holds) { snaps.add(await tx.get(r)); }
      if (!req.exists) throw StateError('Solicitação não encontrada.');
      for (var i = 0; i < holds.length; i++) {
        if (snaps[i].exists && snaps[i].data()?['solicitacaoId'] == ref.id) tx.delete(holds[i]);
      }
      tx.update(ref, {'status': novoStatus, 'atualizadoEm': FieldValue.serverTimestamp()});
      tx.set(notif, {
        'destinatarioTipo': admin ? 'cliente' : 'admin',
        'destinatarioUid': admin ? dados['uid'] : '',
        'solicitacaoId': ref.id,
        'titulo': admin ? 'Solicitação de remarcação recusada' : 'Proposta recusada',
        'mensagem': admin ? 'A Kell não pôde aceitar a solicitação de remarcação.' : 'O cliente não aceitou a nova data sugerida.',
        'lida': false, 'criadoEm': FieldValue.serverTimestamp(),
      });
    });
  }

  static Future<void> recusarPedido(DocumentReference<Map<String, dynamic>> r, Map<String, dynamic> d) =>
      _liberar(ref: r, dados: d, novoStatus: 'recusada', admin: true);
  static Future<void> recusarProposta(DocumentReference<Map<String, dynamic>> r, Map<String, dynamic> d) =>
      _liberar(ref: r, dados: d, novoStatus: 'recusada', admin: false);

  static Future<void> proporOutroHorario({
    required DocumentReference<Map<String, dynamic>> ref,
    required Map<String, dynamic> dados,
    required DateTime proposta,
  }) async {
    final duracao = (dados['duracaoMinutos'] as num?)?.toInt() ?? 60;
    final anterior = dados['dataHoraSolicitada'];
    if (anterior is! Timestamp) throw StateError('Solicitação inválida.');
    final holdsAntigos = _refs('reservas_remarcacao', anterior.toDate(), duracao);
    final holdsNovos = _refs('reservas_remarcacao', proposta, duracao);
    final ocupados = _refs('horarios', proposta, duracao);
    final bloqueios = _bloqueios(proposta, duracao);
    final notif = banco.collection('notificacoes').doc();

    await banco.runTransaction((tx) async {
      final req = await tx.get(ref);
      final antigos = <DocumentSnapshot<Map<String, dynamic>>>[];
      final novos = <DocumentSnapshot<Map<String, dynamic>>>[];
      final ocupadosSnap = <DocumentSnapshot<Map<String, dynamic>>>[];
      final bloqueiosSnap = <DocumentSnapshot<Map<String, dynamic>>>[];
      for (final r in holdsAntigos) { antigos.add(await tx.get(r)); }
      for (final r in holdsNovos) { novos.add(await tx.get(r)); }
      for (final r in ocupados) { ocupadosSnap.add(await tx.get(r)); }
      for (final r in bloqueios) { bloqueiosSnap.add(await tx.get(r)); }
      if (!req.exists || req.data()?['status'] != 'aguardando_admin') throw StateError('Esta solicitação já foi processada.');
      if (ocupadosSnap.any((d) => d.exists) || bloqueiosSnap.any((d) => d.exists)) throw StateError('A data sugerida está ocupada ou bloqueada.');
      if (novos.any((d) => d.exists)) throw StateError('A data sugerida está reservada temporariamente.');
      for (var i = 0; i < holdsAntigos.length; i++) {
        if (antigos[i].exists && antigos[i].data()?['solicitacaoId'] == ref.id) tx.delete(holdsAntigos[i]);
      }
      for (var i = 0; i < holdsNovos.length; i++) {
        final d = proposta.add(Duration(hours: i));
        tx.set(holdsNovos[i], {
          'uid': dados['uid'], 'agendamentoId': dados['agendamentoId'],
          'solicitacaoId': ref.id, 'data': chaveData(d),
          'hora': '${two(d.hour)}:00', 'criadoEm': FieldValue.serverTimestamp(),
        });
      }
      tx.update(ref, {
        'status': 'aguardando_cliente',
        'dataHoraProposta': Timestamp.fromDate(proposta),
        'atualizadoEm': FieldValue.serverTimestamp(),
      });
      tx.set(notif, {
        'destinatarioTipo': 'cliente', 'destinatarioUid': dados['uid'],
        'solicitacaoId': ref.id, 'titulo': 'A Kell sugeriu outro horário',
        'mensagem': 'Foi sugerida uma nova data: ${fmt(proposta)}. Confira em Meus horários.',
        'lida': false, 'criadoEm': FieldValue.serverTimestamp(),
      });
    });
  }
}

// ---------- Diálogo de escolha de data/horário ----------
class _DialogHorarioRemarcacao extends StatefulWidget {
  final int duracao;
  const _DialogHorarioRemarcacao({required this.duracao});
  @override
  State<_DialogHorarioRemarcacao> createState() => _DialogHorarioRemarcacaoState();
}

class _DialogHorarioRemarcacaoState extends State<_DialogHorarioRemarcacao> {
  DateTime data = DateTime.now().add(const Duration(days: 1));
  String? hora;
  static const horas = ['09:00','10:00','11:00','13:00','14:00','15:00','16:00','17:00'];
  bool cabe(String h) {
    final inicio = int.parse(h.substring(0,2));
    final qtd = (widget.duracao / 60).ceil();
    for (var i=0; i<qtd; i++) { if (inicio+i == 12 || inicio+i > 17) return false; }
    return true;
  }
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Escolher novo horário'),
    content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      OutlinedButton.icon(
          onPressed: () async {
            final d = await showDatePicker(context: context, initialDate: data,
                firstDate: DateTime.now(), lastDate: DateTime.now().add(const Duration(days: 90)),
                selectableDayPredicate: (d) => d.weekday != DateTime.sunday);
            if (d != null) setState(() { data=d; hora=null; });
          }, icon: const Icon(Icons.calendar_month),
          label: Text('${two(data.day)}/${two(data.month)}/${data.year}')),
      DropdownButtonFormField<String>(
          initialValue: hora, decoration: const InputDecoration(labelText: 'Horário'),
          items: [for (final h in horas.where(cabe)) DropdownMenuItem(value:h, child:Text(h))],
          onChanged: (v) => setState(() => hora=v)),
      const SizedBox(height: 8), Text('${widget.duracao} minutos de duração.'),
    ]),
    actions: [
      TextButton(onPressed:()=>Navigator.pop(context), child:const Text('Cancelar')),
      FilledButton(onPressed: hora==null ? null : () {
        final h=int.parse(hora!.substring(0,2));
        Navigator.pop(context, DateTime(data.year,data.month,data.day,h));
      }, child: const Text('Confirmar')),
    ],
  );
}

// ---------- Remarcações no painel administrativo ----------
class AdminReschedulePage extends StatelessWidget {
  const AdminReschedulePage({super.key});
  static const bordo = Color(0xFF49000E);

  Future<void> _acao(BuildContext context, Future<void> Function() executar) async {
    try {
      await executar();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Operação realizada com sucesso.')),
        );
      }
    } on StateError catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } on FirebaseException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(e.code == 'permission-denied' ? 'Permissão negada. Atualize as regras do Firestore.' : 'Não foi possível concluir a operação.'),
        ));
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Ocorreu um erro ao processar a remarcação.')),
        );
      }
    }
  }

  Future<void> _propor(BuildContext context, DocumentReference<Map<String,dynamic>> ref, Map<String,dynamic> dados) async {
    final duracao = (dados['duracaoMinutos'] as num?)?.toInt() ?? 60;
    final nova = await showDialog<DateTime>(context: context, builder: (_) => _DialogHorarioRemarcacao(duracao:duracao));
    if (nova == null || !context.mounted) return;
    await _acao(context, () => RemarcacaoService.proporOutroHorario(ref:ref,dados:dados,proposta:nova));
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(
    stream: FirebaseFirestore.instance.collection('solicitacoes_remarcacao').snapshots(),
    builder: (context, snapshot) {
      if (snapshot.hasError) return const Center(child: Text('Não foi possível carregar as solicitações.'));
      if (snapshot.connectionState == ConnectionState.waiting) return const Center(child:CircularProgressIndicator());
      final docs = snapshot.data?.docs.where((d) => ['aguardando_admin','aguardando_cliente'].contains(d.data()['status'])).toList() ?? [];
      docs.sort((a,b) {
        final aa=a.data()['criadoEm']; final bb=b.data()['criadoEm'];
        if (aa is Timestamp && bb is Timestamp) return bb.compareTo(aa); return 0;
      });
      if (docs.isEmpty) return const Center(child:Text('Nenhuma solicitação de remarcação pendente.'));
      return ListView(padding:const EdgeInsets.all(12), children:[
        const Padding(padding:EdgeInsets.all(8), child:Text('Solicitações de remarcação',style:TextStyle(fontSize:19,fontWeight:FontWeight.bold,color:bordo))),
        for (final doc in docs) Builder(builder:(context) {
          final d=doc.data(); final status=d['status'] as String? ?? '';
          final atual=d['dataHoraAtual']; final solicitada=d['dataHoraSolicitada']; final proposta=d['dataHoraProposta'];
          return Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(d['servico'] as String? ?? 'Serviço',style:const TextStyle(fontWeight:FontWeight.bold,color:bordo)),
            const SizedBox(height:6),
            Text('Data original: ${atual is Timestamp ? fmt(atual.toDate()) : '--'}'),
            Text('Pedido: ${solicitada is Timestamp ? fmt(solicitada.toDate()) : '--'}'),
            Text('Status: ${status == 'aguardando_admin' ? 'Aguardando análise' : 'Aguardando resposta do cliente'}'),
            if (proposta is Timestamp) Text('Proposta enviada: ${fmt(proposta.toDate())}'),
            if (status=='aguardando_admin') Wrap(spacing:8,runSpacing:4,children:[
              FilledButton(onPressed:()=>_acao(context,()=>RemarcacaoService.aceitarPedido(doc.reference,d)),child:const Text('Aceitar horário')),
              OutlinedButton(onPressed:()=>_propor(context,doc.reference,d),child:const Text('Sugerir outro')),
              TextButton(onPressed:()=>_acao(context,()=>RemarcacaoService.recusarPedido(doc.reference,d)),child:const Text('Recusar')),
            ]),
          ])));
        }),
      ]);
    },
  );
}

// ---------- Meus agendamentos e remarcações ----------
class MyBookingsPage extends StatelessWidget {
  const MyBookingsPage({super.key});
  static const bordo = Color(0xFF49000E);

  Future<void> _solicitar(BuildContext context, QueryDocumentSnapshot<Map<String,dynamic>> ag) async {
    final dados=ag.data();
    final duracao=(dados['duracaoMinutos'] as num?)?.toInt() ?? 60;
    final nova=await showDialog<DateTime>(context:context,builder:(_)=>_DialogHorarioRemarcacao(duracao:duracao));
    if (nova==null) return;
    final user=FirebaseAuth.instance.currentUser;
    if (user==null) return;
    try {
      await RemarcacaoService.solicitar(agendamentoId:ag.id,dados:dados,novaData:nova,uid:user.uid);
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Solicitação enviada à Kell. Aguarde a resposta.')));
    } on StateError catch(e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.message)));
    } on FirebaseException catch(e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.code=='permission-denied'?'As regras do Firestore ainda precisam ser atualizadas.':'Não foi possível solicitar a remarcação.')));
    } catch (_) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Ocorreu um erro. Tente novamente.')));
    }
  }

  Future<void> _continuarPagamento(BuildContext context, QueryDocumentSnapshot<Map<String,dynamic>> doc) async {
    final dados = doc.data();
    final dataHora = dados['dataHora'];
    if (dataHora is! Timestamp) return;
    final service = Service(
      dados['servico'] as String? ?? 'Procedimento',
      (dados['duracaoMinutos'] as num?)?.toInt() ?? 60,
      (dados['valorTotal'] as num?)?.toDouble() ?? 0,
      'Agendamento',
    );
    await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => PaymentPage(
      service: service,
      when: dataHora.toDate(),
      existingAgendamentoId: doc.id,
    )));
  }

  Future<void> _responderProposta(BuildContext context, QueryDocumentSnapshot<Map<String,dynamic>> req, bool aceitar) async {
    try {
      if (aceitar) {
        await RemarcacaoService.aceitarProposta(req.reference,req.data());
      } else {
        await RemarcacaoService.recusarProposta(req.reference,req.data());
      }
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(aceitar?'Nova data confirmada!':'Proposta recusada. Seu horário original foi mantido.')));
    } on StateError catch(e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.message)));
    } on FirebaseException catch(e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.code=='permission-denied'?'As regras do Firestore precisam ser atualizadas.':'Não foi possível responder à proposta.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final usuario = FirebaseAuth.instance.currentUser;
    if (usuario == null) {
      return const Center(child: Text('Entre na sua conta para ver os horários.'));
    }

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('agendamentos')
          .where('uid', isEqualTo: usuario.uid)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Center(child: Text('Não foi possível carregar seus agendamentos.'));
        }
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        final docs = snapshot.data?.docs.toList() ?? [];
        docs.sort((a, b) {
          final da = a.data()['dataHora'];
          final db = b.data()['dataHora'];
          if (da is Timestamp && db is Timestamp) return da.compareTo(db);
          return 0;
        });
        final agora = DateTime.now();
        final proximos = docs.where((doc) {
          final dados = doc.data();
          final status = dados['status'] as String? ?? '';
          final data = dados['dataHora'];
          return status != 'cancelado' &&
              (status == 'aguardando_pagamento' ||
                  (data is Timestamp && !data.toDate().isBefore(agora)));
        }).toList();
        final historico = docs.where((doc) {
          final dados = doc.data();
          final status = dados['status'] as String? ?? '';
          final data = dados['dataHora'];
          return status == 'cancelado' ||
              (data is Timestamp && data.toDate().isBefore(agora));
        }).toList()
          ..sort((a, b) {
            final da = a.data()['dataHora'];
            final db = b.data()['dataHora'];
            if (da is Timestamp && db is Timestamp) return db.compareTo(da);
            return 0;
          });

        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance
              .collection('solicitacoes_remarcacao')
              .where('uid', isEqualTo: usuario.uid)
              .snapshots(),
          builder: (context, rs) {
            final solicitacoes = rs.data?.docs ?? [];
            final pendentes = solicitacoes.where((req) =>
                ['aguardando_admin', 'aguardando_cliente'].contains(req.data()['status']));
            final encerradas = solicitacoes.where((req) =>
                ['concluida', 'recusada'].contains(req.data()['status']));

            return DefaultTabController(
              length: 2,
              child: Column(
                children: [
                  const Material(
                    color: Color(0xFFFAF5F1),
                    child: TabBar(
                      labelColor: bordo,
                      indicatorColor: bordo,
                      tabs: [
                        Tab(icon: Icon(Icons.event_available), text: 'Próximos'),
                        Tab(icon: Icon(Icons.history), text: 'Histórico'),
                      ],
                    ),
                  ),
                  Expanded(
                    child: TabBarView(
                      children: [
                        ListView(
                          padding: const EdgeInsets.all(12),
                          children: [
                            if (rs.hasError) const Text('Não foi possível carregar as solicitações.'),
                            if (pendentes.isNotEmpty)
                              const Padding(
                                padding: EdgeInsets.all(8),
                                child: Text('Solicitações de remarcação', style: TextStyle(
                                  fontSize: 18, fontWeight: FontWeight.bold, color: bordo,
                                )),
                              ),
                            for (final req in pendentes)
                              Card(
                                color: const Color(0xFFF2E3DA),
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(req.data()['servico'] as String? ?? 'Serviço', style: const TextStyle(fontWeight: FontWeight.bold, color: bordo)),
                                      Text('Status: ${req.data()['status'] == 'aguardando_admin' ? 'Aguardando análise da Kell' : 'Aguardando sua resposta'}'),
                                      if (req.data()['dataHoraProposta'] is Timestamp) ...[
                                        Text('Nova sugestão: ${fmt((req.data()['dataHoraProposta'] as Timestamp).toDate())}'),
                                        const SizedBox(height: 8),
                                        Wrap(spacing: 8, children: [
                                          FilledButton(onPressed: () => _responderProposta(context, req, true), child: const Text('Aceitar nova data')),
                                          OutlinedButton(onPressed: () => _responderProposta(context, req, false), child: const Text('Recusar proposta')),
                                        ]),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            const Padding(
                              padding: EdgeInsets.all(8),
                              child: Text('Meus próximos agendamentos', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: bordo)),
                            ),
                            if (proximos.isEmpty)
                              const Padding(padding: EdgeInsets.all(20), child: Text('Você não possui próximos agendamentos.', textAlign: TextAlign.center)),
                            for (final doc in proximos)
                              _cartaoAgendamento(context, doc),
                          ],
                        ),
                        ListView(
                          padding: const EdgeInsets.all(12),
                          children: [
                            const Padding(
                              padding: EdgeInsets.all(8),
                              child: Text('Seus procedimentos anteriores', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: bordo)),
                            ),
                            if (historico.isEmpty)
                              const Padding(padding: EdgeInsets.all(20), child: Text('Seu histórico aparecerá aqui após os atendimentos ou cancelamentos.', textAlign: TextAlign.center)),
                            for (final doc in historico)
                              _cartaoAgendamento(context, doc, mostrarRemarcar: false),
                            if (encerradas.isNotEmpty) ...[
                              const Padding(
                                padding: EdgeInsets.fromLTRB(8, 18, 8, 8),
                                child: Text('Solicitações de remarcação anteriores', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: bordo)),
                              ),
                              for (final req in encerradas)
                                Card(
                                  color: Colors.white,
                                  child: ListTile(
                                    leading: const Icon(Icons.event_repeat, color: bordo),
                                    title: Text(req.data()['servico'] as String? ?? 'Procedimento'),
                                    subtitle: Text(req.data()['status'] == 'concluida' ? 'Remarcação concluída' : 'Proposta recusada'),
                                    trailing: req.data()['dataHoraSolicitada'] is Timestamp
                                        ? Text(fmt((req.data()['dataHoraSolicitada'] as Timestamp).toDate()), textAlign: TextAlign.end, style: const TextStyle(fontSize: 11))
                                        : null,
                                  ),
                                ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _cartaoAgendamento(
      BuildContext context,
      QueryDocumentSnapshot<Map<String, dynamic>> doc, {
        bool mostrarRemarcar = true,
      }) {
    final dados = doc.data();
    final status = dados['status'] as String? ?? '';
    final dataHora = dados['dataHora'];
    final dataPassada = dataHora is Timestamp && dataHora.toDate().isBefore(DateTime.now());
    final cancelado = status == 'cancelado';
    final concluido = status == 'confirmado' && dataPassada;
    final cor = cancelado ? Colors.red : concluido ? Colors.green : status == 'confirmado' ? Colors.green : Colors.orange;
    final rotulo = cancelado ? 'Cancelado' : concluido ? 'Concluído' : status == 'aguardando_pagamento' ? 'Aguardando pagamento' : 'Confirmado';
    final valorTotal = (dados['valorTotal'] as num?)?.toDouble();

    return Card(
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(cancelado ? Icons.event_busy : concluido ? Icons.check_circle : Icons.event, color: cor),
              title: Text(dados['servico'] as String? ?? 'Serviço', style: const TextStyle(fontWeight: FontWeight.bold, color: bordo)),
              subtitle: Text(dataHora is Timestamp ? fmt(dataHora.toDate()) : 'Data não informada'),
              trailing: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(rotulo, style: TextStyle(color: cor, fontSize: 11, fontWeight: FontWeight.w600)),
                  if (valorTotal != null) Text(brl(valorTotal), style: const TextStyle(fontSize: 11)),
                ],
              ),
            ),
            if (cancelado && (dados['motivoCancelamento'] as String? ?? '').isNotEmpty)
              Text('Motivo: ${dados['motivoCancelamento']}', style: const TextStyle(color: Colors.red)),
            if (status == 'aguardando_pagamento')
              SizedBox(width: double.infinity, child: FilledButton.icon(
                onPressed: () => _continuarPagamento(context, doc),
                icon: const Icon(Icons.pix), label: const Text('Continuar pagamento do sinal'),
              )),
            if (mostrarRemarcar && status == 'confirmado' && !dataPassada)
              SizedBox(width: double.infinity, child: OutlinedButton.icon(
                onPressed: () => _solicitar(context, doc),
                icon: const Icon(Icons.event_repeat),
                label: const Text('Solicitar remarcação'),
                style: OutlinedButton.styleFrom(foregroundColor: bordo),
              )),
          ],
        ),
      ),
    );
  }
}


// ---------- Financeiro administrativo ----------
class AdminFinancePage extends StatefulWidget {
  const AdminFinancePage({super.key});
  @override
  State<AdminFinancePage> createState() => _AdminFinancePageState();
}

class _AdminFinancePageState extends State<AdminFinancePage> {
  static const bordo = Color(0xFF49000E);

  String periodo = 'mes';
  DateTimeRange? periodoPersonalizado;

  DateTime get inicio {
    final agora = DateTime.now();
    if (periodo == 'personalizado' && periodoPersonalizado != null) {
      return DateTime(periodoPersonalizado!.start.year, periodoPersonalizado!.start.month, periodoPersonalizado!.start.day);
    }
    if (periodo == 'semana') return DateTime(agora.year, agora.month, agora.day).subtract(Duration(days: agora.weekday - 1));
    if (periodo == 'hoje') return DateTime(agora.year, agora.month, agora.day);
    if (periodo == 'anterior') return DateTime(agora.year, agora.month - 1, 1);
    return DateTime(agora.year, agora.month, 1);
  }

  DateTime get fim {
    final agora = DateTime.now();
    if (periodo == 'personalizado' && periodoPersonalizado != null) {
      final d = periodoPersonalizado!.end;
      return DateTime(d.year, d.month, d.day + 1);
    }
    if (periodo == 'hoje') return inicio.add(const Duration(days: 1));
    if (periodo == 'semana') return inicio.add(const Duration(days: 7));
    if (periodo == 'anterior') return DateTime(agora.year, agora.month, 1);
    return DateTime(agora.year, agora.month + 1, 1);
  }

  Future<void> _selecionarPeriodoPersonalizado() async {
    final agora = DateTime.now();
    final escolhido = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(agora.year + 2, 12, 31),
      initialDateRange: periodoPersonalizado ?? DateTimeRange(
        start: DateTime(agora.year, agora.month, 1),
        end: DateTime(agora.year, agora.month, agora.day),
      ),
      helpText: 'Selecione o período financeiro',
      saveText: 'Aplicar',
    );
    if (escolhido != null && mounted) {
      setState(() {
        periodoPersonalizado = escolhido;
        periodo = 'personalizado';
      });
    }
  }

  String _dataCurta(DateTime data) =>
      '${data.day.toString().padLeft(2, '0')}/${data.month.toString().padLeft(2, '0')}/${data.year}';

  String _chaveAtendimento(Map<String, dynamic> dados) {
    final id = dados['agendamentoId']?.toString();
    if (id != null && id.isNotEmpty) return id;
    final data = dados['dataRecebimento'];
    final dia = data is Timestamp ? data.toDate() : DateTime(2000);
    return '${dados['cliente'] ?? ''}|${dados['servico'] ?? ''}|${dia.year}-${dia.month}-${dia.day}';
  }

  Future<void> _registrarRecebimento() async {
    final cliente = TextEditingController();
    final servico = TextEditingController();
    final valor = TextEditingController();
    final obs = TextEditingController();
    String forma = 'Pix';
    final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, setD) => AlertDialog(
      title: const Text('Registrar recebimento'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: cliente, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Nome da cliente')),
        TextField(controller: servico, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Procedimento')),
        TextField(controller: valor, keyboardType: TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Valor recebido (R\$)')),
        DropdownButtonFormField<String>(initialValue: forma, decoration: const InputDecoration(labelText: 'Forma de pagamento'), items: const ['Pix','Dinheiro','Cartão de débito','Cartão de crédito','Transferência','Outro'].map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(), onChanged:(v)=>setD(()=>forma=v??'Pix')),
        TextField(controller: obs, decoration: const InputDecoration(labelText: 'Observação (opcional)')),
      ])),
      actions: [TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')), FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Salvar recebimento'))],
    )));
    if (ok != true) return;
    final rawValor = valor.text.trim();
    final normalizado = rawValor.contains(',') ? rawValor.replaceAll('.', '').replaceAll(',', '.') : rawValor;
    final v = double.tryParse(normalizado);
    if (cliente.text.trim().isEmpty || servico.text.trim().isEmpty || v == null || v <= 0) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Informe cliente, procedimento e um valor válido.')));
      return;
    }
    try {
      await FirebaseFirestore.instance.collection('recebimentos').add({
        'cliente': cliente.text.trim(), 'servico': servico.text.trim(), 'valor': v,
        'formaPagamento': forma, 'observacao': obs.text.trim(),
        'dataRecebimento': Timestamp.now(), 'criadoPor': FirebaseAuth.instance.currentUser?.uid,
        'criadoEm': FieldValue.serverTimestamp(),
      });
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Recebimento registrado.')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Não foi possível registrar: $e')));
    }
  }

  Future<void> _registrarDespesa({bool recorrente = false}) async {
    final descricao = TextEditingController();
    final valor = TextEditingController();
    final obs = TextEditingController();
    String categoria = 'Materiais e insumos';
    String frequencia = 'mensal';
    final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx,setD)=>AlertDialog(
      title: Text(recorrente ? 'Nova despesa recorrente' : 'Registrar despesa'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: descricao, decoration: const InputDecoration(labelText: 'Descrição')),
        TextField(controller: valor, keyboardType: TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Valor (R\$)')),
        DropdownButtonFormField<String>(initialValue: categoria, decoration: const InputDecoration(labelText: 'Categoria'), items: const ['Materiais e insumos','Aluguel','Água e energia','Internet e telefone','Marketing','Manutenção','Outros'].map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(), onChanged:(v)=>setD(()=>categoria=v??categoria)),
        if (recorrente) DropdownButtonFormField<String>(initialValue: frequencia, decoration: const InputDecoration(labelText: 'Repetição'), items: const [DropdownMenuItem(value:'mensal',child:Text('Todo mês')),DropdownMenuItem(value:'semanal',child:Text('Toda semana'))], onChanged:(v)=>setD(()=>frequencia=v??'mensal')),
        TextField(controller: obs, decoration: const InputDecoration(labelText: 'Observação (opcional)')),
        if (recorrente) const Padding(padding: EdgeInsets.only(top:8), child: Text('O primeiro lançamento será criado agora. Os próximos poderão ser gerados pela aba Financeiro.', style: TextStyle(fontSize:12))),
      ])),
      actions: [TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Salvar'))],
    )));
    if (ok != true) return;
    final rawValor = valor.text.trim();
    final normalizado = rawValor.contains(',') ? rawValor.replaceAll('.', '').replaceAll(',', '.') : rawValor;
    final v = double.tryParse(normalizado);
    if (descricao.text.trim().isEmpty || v == null || v <= 0) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Informe descrição e valor válido.')));
      return;
    }
    final db = FirebaseFirestore.instance;
    try {
      final despesa = {'descricao':descricao.text.trim(),'valor':v,'categoria':categoria,'observacao':obs.text.trim(),'dataDespesa':Timestamp.now(),'recorrente':recorrente,'criadoPor':FirebaseAuth.instance.currentUser?.uid,'criadoEm':FieldValue.serverTimestamp()};
      await db.collection('despesas').add(despesa);
      if (recorrente) await db.collection('despesas_recorrentes').add({'descricao':descricao.text.trim(),'valor':v,'categoria':categoria,'observacao':obs.text.trim(),'frequencia':frequencia,'ativa':true,'ultimaGeracao':Timestamp.now(),'criadoPor':FirebaseAuth.instance.currentUser?.uid,'criadoEm':FieldValue.serverTimestamp()});
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Despesa registrada.')));
    } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Não foi possível salvar: $e'))); }
  }

  Future<void> _gerarRecorrentes() async {
    final db = FirebaseFirestore.instance;
    try {
      final snap = await db.collection('despesas_recorrentes').where('ativa', isEqualTo: true).get();
      int criadas = 0;
      final agora = DateTime.now();
      for (final d in snap.docs) {
        final dados = d.data();
        final ultima = dados['ultimaGeracao'];
        if (ultima is Timestamp) {
          final u = ultima.toDate();
          final mesmaCompetencia = dados['frequencia'] == 'semanal'
              ? agora.difference(u).inDays < 7
              : (u.year == agora.year && u.month == agora.month);
          if (mesmaCompetencia) continue;
        }
        await db.collection('despesas').add({'descricao':dados['descricao'],'valor':dados['valor'],'categoria':dados['categoria'],'observacao':dados['observacao'] ?? '', 'dataDespesa':Timestamp.now(),'recorrente':true,'recorrenciaId':d.id,'criadoPor':FirebaseAuth.instance.currentUser?.uid,'criadoEm':FieldValue.serverTimestamp()});
        await d.reference.update({'ultimaGeracao':Timestamp.now()});
        criadas++;
      }
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(criadas == 0 ? 'As despesas recorrentes já foram lançadas neste período.' : '$criadas despesa(s) recorrente(s) gerada(s).')));
    } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erro ao gerar despesas: $e'))); }
  }

  Widget _cardIndicador(String titulo, String valor, IconData icone, Color cor) {
    return Card(
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: bordo.withValues(alpha: 0.08)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(children: [
              Icon(icone, color: cor, size: 19),
              const SizedBox(width: 6),
              Expanded(child: Text(titulo, style: const TextStyle(fontSize: 12, color: Colors.black54))),
            ]),
            const SizedBox(height: 8),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(valor, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold, color: bordo)),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final db = FirebaseFirestore.instance;
    return StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(
      stream: db.collection('recebimentos').snapshots(),
      builder: (context, rs) => StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(
        stream: db.collection('despesas').snapshots(),
        builder: (context, ds) {
          if (rs.hasError || ds.hasError) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('Não foi possível carregar os dados financeiros. Confira as regras do Firestore.'),
              ),
            );
          }
          if (!rs.hasData || !ds.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          final todosRecebimentos = rs.data!.docs;
          final todasDespesas = ds.data!.docs;
          final recebimentos = todosRecebimentos.where((d) {
            final x = d.data()['dataRecebimento'];
            return x is Timestamp && !x.toDate().isBefore(inicio) && x.toDate().isBefore(fim);
          }).toList();
          final despesas = todasDespesas.where((d) {
            final x = d.data()['dataDespesa'];
            return x is Timestamp && !x.toDate().isBefore(inicio) && x.toDate().isBefore(fim);
          }).toList();

          final entradas = recebimentos.fold<double>(
            0, (total, d) => total + ((d.data()['valor'] as num?)?.toDouble() ?? 0),
          );
          final saidas = despesas.fold<double>(
            0, (total, d) => total + ((d.data()['valor'] as num?)?.toDouble() ?? 0),
          );

          final atendimentos = <String>{};
          final porProcedimento = <String, double>{};
          for (final doc in recebimentos) {
            final dados = doc.data();
            atendimentos.add(_chaveAtendimento(dados));
            final nome = (dados['servico'] ?? 'Não informado').toString();
            porProcedimento[nome] = (porProcedimento[nome] ?? 0) +
                ((dados['valor'] as num?)?.toDouble() ?? 0);
          }
          final quantidadeAtendimentos = atendimentos.length;
          final media = quantidadeAtendimentos == 0 ? 0.0 : entradas / quantidadeAtendimentos;
          final procedimentosOrdenados = porProcedimento.entries.toList()
            ..sort((a, b) => b.value.compareTo(a.value));

          // O gráfico sempre compara os seis meses mais recentes, independentemente do filtro.
          final agora = DateTime.now();
          final dadosMensais = <Map<String, dynamic>>[];
          for (int i = 5; i >= 0; i--) {
            final mes = DateTime(agora.year, agora.month - i, 1);
            final proximoMes = DateTime(mes.year, mes.month + 1, 1);
            final totalEntradas = todosRecebimentos.where((d) {
              final x = d.data()['dataRecebimento'];
              return x is Timestamp && !x.toDate().isBefore(mes) && x.toDate().isBefore(proximoMes);
            }).fold<double>(0, (t, d) => t + ((d.data()['valor'] as num?)?.toDouble() ?? 0));
            final totalDespesas = todasDespesas.where((d) {
              final x = d.data()['dataDespesa'];
              return x is Timestamp && !x.toDate().isBefore(mes) && x.toDate().isBefore(proximoMes);
            }).fold<double>(0, (t, d) => t + ((d.data()['valor'] as num?)?.toDouble() ?? 0));
            const nomesMeses = ['Jan','Fev','Mar','Abr','Mai','Jun','Jul','Ago','Set','Out','Nov','Dez'];
            dadosMensais.add({
              'mes': nomesMeses[mes.month - 1],
              'entradas': totalEntradas,
              'despesas': totalDespesas,
            });
          }

          // Séries adicionais para os gráficos diário e semanal.
          double somarRecebimentos(DateTime de, DateTime ate) {
            return todosRecebimentos.where((d) {
              final x = d.data()['dataRecebimento'];
              return x is Timestamp && !x.toDate().isBefore(de) && x.toDate().isBefore(ate);
            }).fold<double>(0, (t, d) => t + ((d.data()['valor'] as num?)?.toDouble() ?? 0));
          }

          final dadosDiarios = <Map<String, dynamic>>[];
          for (int i = 6; i >= 0; i--) {
            final dia = DateTime(agora.year, agora.month, agora.day).subtract(Duration(days: i));
            final proximo = dia.add(const Duration(days: 1));
            dadosDiarios.add({
              'rotulo': ['Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb', 'Dom'][dia.weekday - 1],
              'valor': somarRecebimentos(dia, proximo),
            });
          }

          final dadosSemanais = <Map<String, dynamic>>[];
          final inicioSemanaAtual = DateTime(agora.year, agora.month, agora.day)
              .subtract(Duration(days: agora.weekday - 1));
          for (int i = 3; i >= 0; i--) {
            final semana = inicioSemanaAtual.subtract(Duration(days: 7 * i));
            final proxima = semana.add(const Duration(days: 7));
            dadosSemanais.add({
              'rotulo': 'Sem ${4 - i}',
              'valor': somarRecebimentos(semana, proxima),
            });
          }

          final porFormaPagamento = <String, double>{};
          for (final doc in recebimentos) {
            final dados = doc.data();
            final forma = (dados['formaPagamento'] ?? 'Não informado').toString();
            porFormaPagamento[forma] = (porFormaPagamento[forma] ?? 0) +
                ((dados['valor'] as num?)?.toDouble() ?? 0);
          }
          final formasOrdenadas = porFormaPagamento.entries.toList()
            ..sort((a, b) => b.value.compareTo(a.value));

          final lucroLiquido = entradas - saidas;
          final margemLucro = entradas <= 0 ? 0.0 : (lucroLiquido / entradas * 100);

          final itensMovimentacao = <Map<String, dynamic>>[];
          for (final doc in recebimentos) {
            final x = doc.data();
            final data = (x['dataRecebimento'] as Timestamp).toDate();
            itensMovimentacao.add({
              'data': data,
              'widget': Card(
                elevation: 0,
                color: Colors.white,
                child: ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: Color(0xFFE5F3E9),
                    child: Icon(Icons.arrow_downward, color: Colors.green),
                  ),
                  title: Text((x['cliente'] ?? 'Cliente').toString()),
                  subtitle: Text('${x['servico'] ?? 'Procedimento'} • ${x['formaPagamento'] ?? 'Pagamento'}\n${_dataCurta(data)}'),
                  isThreeLine: true,
                  trailing: Text(
                    '+ ${brl((x['valor'] as num?)?.toDouble() ?? 0)}',
                    style: const TextStyle(color: Colors.green, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            });
          }
          for (final doc in despesas) {
            final x = doc.data();
            final data = (x['dataDespesa'] as Timestamp).toDate();
            itensMovimentacao.add({
              'data': data,
              'widget': Card(
                elevation: 0,
                color: Colors.white,
                child: ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: Color(0xFFF8E8E8),
                    child: Icon(Icons.arrow_upward, color: Colors.red),
                  ),
                  title: Text((x['descricao'] ?? 'Despesa').toString()),
                  subtitle: Text('${x['categoria'] ?? 'Outros'} • ${_dataCurta(data)}'),
                  trailing: Text(
                    '- ${brl((x['valor'] as num?)?.toDouble() ?? 0)}',
                    style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            });
          }
          itensMovimentacao.sort((a, b) => (b['data'] as DateTime).compareTo(a['data'] as DateTime));

          String nomePeriodo = periodo == 'hoje'
              ? 'Hoje'
              : periodo == 'semana'
              ? 'Esta semana'
              : periodo == 'anterior'
              ? 'Mês anterior'
              : periodo == 'personalizado'
              ? 'Período personalizado'
              : 'Este mês';

          return ListView(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text('Financeiro', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: bordo)),
                  ),
                  DropdownButton<String>(
                    value: periodo,
                    underline: const SizedBox(),
                    items: const [
                      DropdownMenuItem(value: 'hoje', child: Text('Hoje')),
                      DropdownMenuItem(value: 'semana', child: Text('Semana')),
                      DropdownMenuItem(value: 'mes', child: Text('Este mês')),
                      DropdownMenuItem(value: 'anterior', child: Text('Mês anterior')),
                      DropdownMenuItem(value: 'personalizado', child: Text('Personalizado')),
                    ],
                    onChanged: (v) async {
                      if (v == null) return;
                      if (v == 'personalizado') {
                        await _selecionarPeriodoPersonalizado();
                      } else {
                        setState(() => periodo = v);
                      }
                    },
                  ),
                ],
              ),
              if (periodo == 'personalizado' && periodoPersonalizado != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    '${_dataCurta(inicio)} até ${_dataCurta(fim.subtract(const Duration(days: 1)))}',
                    style: const TextStyle(color: Colors.black54, fontSize: 12),
                  ),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(nomePeriodo, style: const TextStyle(color: Colors.black54, fontSize: 13)),
              ),
              const SizedBox(height: 10),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 1.85,
                children: [
                  _cardIndicador('Saldo do período', brl(entradas - saidas), Icons.account_balance_wallet_outlined, bordo),
                  _cardIndicador('Entradas', brl(entradas), Icons.trending_up, Colors.green),
                  _cardIndicador('Despesas', brl(saidas), Icons.trending_down, Colors.red),
                  _cardIndicador('Atendimentos', quantidadeAtendimentos.toString(), Icons.people_outline, const Color(0xFF9A6B50)),
                ],
              ),
              const SizedBox(height: 8),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 1.85,
                children: [
                  _cardIndicador('Lucro líquido', brl(lucroLiquido), Icons.savings_outlined, lucroLiquido >= 0 ? Colors.green : Colors.red),
                  _cardIndicador('Margem de lucro', '${margemLucro.toStringAsFixed(1).replaceAll('.', ',')}%', Icons.pie_chart_outline, bordo),
                ],
              ),
              const SizedBox(height: 18),
              StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: db.collection('agendamentos').where('status', isEqualTo: 'aguardando_pagamento').snapshots(),
                builder: (context, pendentesSnapshot) {
                  final pendentes = pendentesSnapshot.data?.docs ?? [];
                  final valorPendente = pendentes.fold<double>(0, (total, doc) {
                    final dados = doc.data();
                    return total + ((dados['valorSinal'] as num?)?.toDouble() ?? 0);
                  });
                  return Card(
                    elevation: 0,
                    color: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    child: ListTile(
                      leading: const CircleAvatar(backgroundColor: Color(0xFFFFF1DA), child: Icon(Icons.schedule, color: Color(0xFF9A6B00))),
                      title: const Text('Pagamentos pendentes', style: TextStyle(fontWeight: FontWeight.w600, color: bordo)),
                      subtitle: Text('${pendentes.length} agendamento(s) aguardando pagamento do sinal'),
                      trailing: Text(brl(valorPendente), style: const TextStyle(fontWeight: FontWeight.bold, color: bordo)),
                    ),
                  );
                },
              ),
              const SizedBox(height: 18),
              Card(
                elevation: 0,
                color: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Entradas x despesas', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: bordo)),
                      const SizedBox(height: 3),
                      const Text('Comparativo dos últimos seis meses', style: TextStyle(fontSize: 12, color: Colors.black54)),
                      const SizedBox(height: 14),
                      SizedBox(
                        height: 190,
                        width: double.infinity,
                        child: CustomPaint(painter: _GraficoFinanceiroPainter(dadosMensais)),
                      ),
                      const SizedBox(height: 8),
                      const Wrap(
                        spacing: 18,
                        runSpacing: 6,
                        children: [
                          _LegendaFinanceiro(cor: Colors.green, texto: 'Entradas'),
                          _LegendaFinanceiro(cor: Color(0xFFB5527A), texto: 'Despesas'),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 1.12,
                children: [
                  _CartaoGraficoBarras(titulo: 'Faturamento diário', subtitulo: 'Últimos 7 dias', dados: dadosDiarios, cor: const Color(0xFFB5527A)),
                  _CartaoGraficoBarras(titulo: 'Faturamento semanal', subtitulo: 'Últimas 4 semanas', dados: dadosSemanais, cor: bordo),
                ],
              ),
              const SizedBox(height: 12),
              Card(
                elevation: 0,
                color: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Formas de pagamento', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: bordo)),
                      const SizedBox(height: 4),
                      const Text('Distribuição dos recebimentos no período selecionado', style: TextStyle(fontSize: 12, color: Colors.black54)),
                      const SizedBox(height: 12),
                      if (formasOrdenadas.isEmpty)
                        const Padding(padding: EdgeInsets.all(18), child: Text('Ainda não há recebimentos neste período.', textAlign: TextAlign.center))
                      else
                        Row(
                          children: [
                            SizedBox(width: 132, height: 132, child: CustomPaint(painter: _GraficoRoscaFinanceiroPainter(formasOrdenadas.map((e) => e.value).toList()))),
                            const SizedBox(width: 14),
                            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: formasOrdenadas.take(6).map((item) {
                              final indice = formasOrdenadas.indexOf(item);
                              final cores = _GraficoRoscaFinanceiroPainter.cores;
                              return Padding(padding: const EdgeInsets.only(bottom: 7), child: Row(children: [
                                Container(width: 9, height: 9, decoration: BoxDecoration(color: cores[indice % cores.length], shape: BoxShape.circle)),
                                const SizedBox(width: 6),
                                Expanded(child: Text(item.key, style: const TextStyle(fontSize: 11), overflow: TextOverflow.ellipsis)),
                                Text(brl(item.value), style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600)),
                              ]));
                            }).toList())),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                elevation: 0,
                color: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Desempenho', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: bordo)),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Expanded(child: Text('Média recebida por atendimento', style: TextStyle(color: Colors.black54))),
                          Text(brl(media), style: const TextStyle(fontWeight: FontWeight.bold, color: bordo)),
                        ],
                      ),
                      const Divider(height: 22),
                      const Text('Faturamento por procedimento', style: TextStyle(fontWeight: FontWeight.w600, color: bordo)),
                      const SizedBox(height: 8),
                      if (procedimentosOrdenados.isEmpty)
                        const Text('Ainda não há recebimentos neste período.', style: TextStyle(color: Colors.black54, fontSize: 13))
                      else
                        ...procedimentosOrdenados.take(5).map((item) {
                          final proporcao = entradas <= 0 ? 0.0 : (item.value / entradas).clamp(0.0, 1.0).toDouble();
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(child: Text(item.key, style: const TextStyle(fontSize: 13))),
                                    Text(brl(item.value), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                                  ],
                                ),
                                const SizedBox(height: 5),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(20),
                                  child: LinearProgressIndicator(
                                    value: proporcao,
                                    minHeight: 7,
                                    backgroundColor: const Color(0xFFF1E7E3),
                                    valueColor: const AlwaysStoppedAnimation<Color>(bordo),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              const Text('Ações financeiras', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: bordo)),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: OutlinedButton.icon(onPressed: _registrarRecebimento, icon: const Icon(Icons.add), label: const Text('Recebimento'))),
                  const SizedBox(width: 8),
                  Expanded(child: OutlinedButton.icon(onPressed: () => _registrarDespesa(), icon: const Icon(Icons.remove), label: const Text('Despesa'))),
                ],
              ),
              Row(
                children: [
                  Expanded(child: TextButton.icon(onPressed: () => _registrarDespesa(recorrente: true), icon: const Icon(Icons.repeat), label: const Text('Despesa recorrente'))),
                  Expanded(child: TextButton.icon(onPressed: _gerarRecorrentes, icon: const Icon(Icons.refresh), label: const Text('Gerar recorrentes'))),
                ],
              ),
              const SizedBox(height: 12),
              const Text('Histórico de movimentações', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: bordo)),
              const SizedBox(height: 6),
              if (itensMovimentacao.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('Nenhuma movimentação neste período.', textAlign: TextAlign.center, style: TextStyle(color: Colors.black54)),
                )
              else
                ...itensMovimentacao.map((item) => item['widget'] as Widget),
            ],
          );
        },
      ),
    );
  }
}

class _CartaoGraficoBarras extends StatelessWidget {
  final String titulo;
  final String subtitulo;
  final List<Map<String, dynamic>> dados;
  final Color cor;

  const _CartaoGraficoBarras({required this.titulo, required this.subtitulo, required this.dados, required this.cor});

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 12, 10, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(titulo, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF49000E))),
          Text(subtitulo, style: const TextStyle(fontSize: 10, color: Colors.black54)),
          const SizedBox(height: 12),
          Expanded(child: CustomPaint(painter: _BarrasPequenasPainter(dados, cor))),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: dados.map((d) => Expanded(child: Text(d['rotulo'].toString(), textAlign: TextAlign.center, style: const TextStyle(fontSize: 8, color: Colors.black54), maxLines: 1))).toList()),
        ]),
      ),
    );
  }
}

class _BarrasPequenasPainter extends CustomPainter {
  final List<Map<String, dynamic>> dados;
  final Color cor;
  _BarrasPequenasPainter(this.dados, this.cor);

  @override
  void paint(Canvas canvas, Size size) {
    if (dados.isEmpty || size.width <= 0 || size.height <= 0) return;
    final maximo = dados.fold<double>(0, (m, d) => math.max(m, (d['valor'] as num).toDouble()).toDouble());
    final escala = maximo <= 0 ? 1.0 : maximo;
    final largura = size.width / dados.length;
    final tinta = Paint()..color = cor;
    final grade = Paint()..color = const Color(0xFFEDE5E1)..strokeWidth = 1;
    canvas.drawLine(Offset(0, size.height - 1), Offset(size.width, size.height - 1), grade);
    for (int i = 0; i < dados.length; i++) {
      final valor = (dados[i]['valor'] as num).toDouble();
      final altura = (size.height - 5) * valor / escala;
      final rect = Rect.fromLTWH(largura * i + largura * .22, size.height - altura, largura * .56, altura);
      canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(4)), tinta);
    }
  }

  @override
  bool shouldRepaint(covariant _BarrasPequenasPainter oldDelegate) => oldDelegate.dados != dados || oldDelegate.cor != cor;
}

class _GraficoRoscaFinanceiroPainter extends CustomPainter {
  final List<double> valores;
  _GraficoRoscaFinanceiroPainter(this.valores);
  static const cores = [Color(0xFF49000E), Color(0xFFB5527A), Color(0xFFD8B7A6), Color(0xFF9A6B50), Color(0xFF6E8B83), Color(0xFFB9A0A5)];

  @override
  void paint(Canvas canvas, Size size) {
    final total = valores.fold<double>(0, (a, b) => a + b);
    if (total <= 0 || size.isEmpty) return;
    final lado = math.min(size.width, size.height);
    final rect = Rect.fromCenter(center: Offset(size.width / 2, size.height / 2), width: lado * .9, height: lado * .9);
    final tinta = Paint()..style = PaintingStyle.stroke..strokeWidth = lado * .22..strokeCap = StrokeCap.butt;
    var inicio = -math.pi / 2;
    for (int i = 0; i < valores.length; i++) {
      final varredura = valores[i] / total * math.pi * 2;
      tinta.color = cores[i % cores.length];
      canvas.drawArc(rect, inicio, varredura, false, tinta);
      inicio += varredura;
    }
    final texto = TextPainter(text: TextSpan(text: '100%', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF49000E))), textDirection: TextDirection.ltr)..layout();
    texto.paint(canvas, Offset((size.width - texto.width) / 2, (size.height - texto.height) / 2));
  }

  @override
  bool shouldRepaint(covariant _GraficoRoscaFinanceiroPainter oldDelegate) => oldDelegate.valores != valores;
}

class _LegendaFinanceiro extends StatelessWidget {
  final Color cor;
  final String texto;
  const _LegendaFinanceiro({required this.cor, required this.texto});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(color: cor, borderRadius: BorderRadius.circular(3))),
        const SizedBox(width: 6),
        Text(texto, style: const TextStyle(fontSize: 12, color: Colors.black54)),
      ],
    );
  }
}

class _GraficoFinanceiroPainter extends CustomPainter {
  final List<Map<String, dynamic>> dados;
  _GraficoFinanceiroPainter(this.dados);

  @override
  void paint(Canvas canvas, Size size) {
    if (dados.isEmpty || size.width <= 0 || size.height <= 0) return;

    const margemEsquerda = 8.0;
    const margemDireita = 8.0;
    const margemTopo = 10.0;
    const margemBase = 28.0;
    final areaAltura = size.height - margemTopo - margemBase;
    final areaLargura = size.width - margemEsquerda - margemDireita;
    final maximo = dados.fold<double>(0, (m, d) {
      final a = (d['entradas'] as num).toDouble();
      final b = (d['despesas'] as num).toDouble();
      return math.max(m, math.max(a, b)).toDouble();
    });
    final escala = maximo <= 0 ? 1.0 : maximo * 1.15;

    final grade = Paint()
      ..color = const Color(0xFFEDE5E1)
      ..strokeWidth = 1;
    for (int i = 0; i <= 3; i++) {
      final y = margemTopo + areaAltura * i / 3;
      canvas.drawLine(Offset(margemEsquerda, y), Offset(size.width - margemDireita, y), grade);
    }

    final larguraGrupo = areaLargura / dados.length;
    final larguraBarra = math.min(15.0, larguraGrupo * 0.28);
    final tintaEntrada = Paint()..color = Colors.green;
    final tintaDespesa = Paint()..color = const Color(0xFFB5527A);

    for (int i = 0; i < dados.length; i++) {
      final centro = margemEsquerda + larguraGrupo * (i + 0.5);
      final entrada = (dados[i]['entradas'] as num).toDouble();
      final despesa = (dados[i]['despesas'] as num).toDouble();
      final alturaEntrada = areaAltura * entrada / escala;
      final alturaDespesa = areaAltura * despesa / escala;
      final rectEntrada = Rect.fromLTWH(
        centro - larguraBarra - 2,
        margemTopo + areaAltura - alturaEntrada,
        larguraBarra,
        alturaEntrada,
      );
      final rectDespesa = Rect.fromLTWH(
        centro + 2,
        margemTopo + areaAltura - alturaDespesa,
        larguraBarra,
        alturaDespesa,
      );
      canvas.drawRRect(RRect.fromRectAndRadius(rectEntrada, const Radius.circular(4)), tintaEntrada);
      canvas.drawRRect(RRect.fromRectAndRadius(rectDespesa, const Radius.circular(4)), tintaDespesa);

      final texto = TextPainter(
        text: TextSpan(
          text: dados[i]['mes'].toString(),
          style: const TextStyle(fontSize: 10, color: Colors.black54),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      texto.paint(canvas, Offset(centro - texto.width / 2, size.height - 18));
    }
  }

  @override
  bool shouldRepaint(covariant _GraficoFinanceiroPainter oldDelegate) => oldDelegate.dados != dados;
}