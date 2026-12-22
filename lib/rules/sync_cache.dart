import 'dart:async';

/// Guarda resultados caros da ficha (concessões, habilidades) só até o fim
/// do trecho de código atual: some na próxima microtarefa. Uma tela que
/// monta 30 linhas de perícia calcula as habilidades uma vez, e qualquer
/// mudança feita depois (num toque, num turno) já vê os dados novos.
///
/// [sig] é uma assinatura barata do estado (nível, origem, talentos...): se
/// ela mudar no mesmo trecho, o valor é recalculado.
final _store = Expando<Map<String, (int, Object?)>>();
final _owners = <Object>{};
bool _scheduled = false;

T syncCached<T>(Object owner, String key, int sig, T Function() build) {
  final m = _store[owner] ??= <String, (int, Object?)>{};
  final hit = m[key];
  if (hit != null && hit.$1 == sig) return hit.$2 as T;
  final v = build();
  m[key] = (sig, v);
  _owners.add(owner);
  if (!_scheduled) {
    _scheduled = true;
    scheduleMicrotask(clearSyncCache);
  }
  return v;
}

/// Esquece tudo (também chamado quando a ficha é ressincronizada).
void clearSyncCache() {
  for (final o in _owners) {
    _store[o] = null;
  }
  _owners.clear();
  _scheduled = false;
}
