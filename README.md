# discourse-mini-games

Seis mini-jogos para o Discourse que **gastam e dão pontos**:

| Jogo | Como funciona | Custo | Prêmio (padrão) |
|---|---|---|---|
| ✊ Pedra, Papel, Tesoura | Você escolhe, o servidor sorteia a jogada da casa | 5 | Vitória 9 · Empate 5 · Derrota 0 |
| 🚀 Rocket | O multiplicador sobe até o foguete explodir; saque antes | 5 | 5 × multiplicador (até 20x = 100) |
| 🔤 Palavra do Dia | 5 letras, 6 tentativas, até 5 partidas por dia (palavras diferentes) | 5 | 50 / 40 / 30 / 20 / 15 / 10 conforme a tentativa |
| 🎡 Roleta Premiada | O servidor sorteia o prêmio por peso | 5 | Nada, 1, 5, 10, 100 ou 500 |
| 🎟️ Raspou, ganhou | Raspe o bilhete; o prêmio é sorteado na compra · até 5 bilhetes por dia | 5 | Nada, 20, 50, 100 ou 500 |
| ✏️ Rabisco | Adivinhe o desenho, que aparece em 5 fases · 5 tentativas, até 10 desenhos por dia | 5 | 50 / 35 / 20 / 10 / 5 conforme a tentativa |

Página: `/jogos` (link "Jogos" na barra lateral).

## Instalação

No `containers/app.yml`:

```yaml
hooks:
  after_code:
    - exec:
        cd: $home/plugins
        cmd:
          - git clone https://github.com/forumwestan/westan-mini-games.git
```

Depois `./launcher rebuild app` e ative **mini games enabled** em Configurações.

**Modo só equipe (padrão):** `mini games staff only` vem ligado. Só moderadores e admins
jogam e veem o link "Jogos". Quando terminar os testes, desligue para liberar a todos.

## De onde vêm os pontos

Configuração `mini_games_wallet_backend`:

- **`westan`** (padrão): usa a carteira do **discourse-westan-pontos**. Precisa dele instalado
  e com `westan_points_enabled` ligado.
  - Cada jogada aparece no extrato do usuário como **"Jogo: Roleta Premiada"** (−5) e cada
    prêmio como **"Prêmio: Roleta Premiada"** (+N), com `event_key` `mini_games:play:<id>` /
    `mini_games:payout:<id>`. O índice único de `event_key` do westan-pontos também impede
    cobrança ou prêmio em dobro.
  - Antes de cada jogada, os pontos vencidos são expirados (`Ledger.expire_due_points!`),
    igual ao resgate de benefícios. Ninguém joga com ponto que já devia ter expirado.
  - A carteira Westan é travada antes do débito (mesma trava de transferências e resgates).
    Jogar, transferir e resgatar ao mesmo tempo nunca gasta o mesmo ponto.
  - Prêmios expiram no mesmo ciclo dos pontos ganhos (`Ledger.expiration_date_for`).
  - Tipo do lançamento: hoje usa os tipos que já existem (`redemption` para jogar,
    `adjustment` para prêmios). Se `game_play` e `game_prize` forem adicionados a
    `WestanPoints::Transaction::KINDS`, o plugin passa a usá-los sozinho. Assim relatórios
    separam jogos de resgates e ajustes manuais.
  - Para dar ou tirar pontos, use o ajuste de admin do próprio westan-pontos.
- **`ledger`**: carteira própria do plugin, para testes. Admin dá pontos com
  `POST /jogos/admin/grant.json` (`username`, `amount`).
- **`gamification`**: score events do discourse-gamification oficial (não testado).

## Regras anti-trapaça

Princípio: **o navegador nunca decide nada.** Ele só envia a intenção ("joguei pedra",
"quero sacar") e mostra o que o servidor respondeu.

1. **Sorteio no servidor** com `SecureRandom` (jogada da casa, fatia da roleta, ponto de explosão).
2. **Segredos nunca saem do servidor** enquanto a partida está ativa: ponto de explosão do
   Rocket e resposta da Palavra do Dia só são revelados quando a rodada termina.
3. **Débito antes de jogar, na mesma transação** em que a rodada é criada. Sem saldo, sem rodada.
4. **Lock por usuário** (`SELECT … FOR UPDATE`): abrir 10 abas e clicar ao mesmo tempo não
   permite gastar o mesmo ponto duas vezes — as jogadas são enfileiradas.
5. **Idempotência**: cada clique tem uma chave única; repetir a requisição (duplo clique,
   retry, replay) devolve a mesma rodada sem cobrar nem pagar de novo.
6. **Pagamento único**: a rodada só paga se estiver `active` (com lock da rodada) e o banco
   tem índice único `(round_id, reason)` no extrato — impossível receber duas vezes.
7. **Rocket pelo relógio do servidor**: o multiplicador do saque é calculado pelo tempo
   decorrido no servidor, não pelo número na tela. Atraso de rede conta contra o jogador.
8. **Restrições no banco**: 1 partida da Palavra do Dia em andamento e uma vaga numerada por partida do dia; 1 foguete ativo por usuário.
9. **Palavra do Dia sorteada por usuário**: cada pessoa recebe palavras próprias (SecureRandom), sem repetir as que viu recentemente. Passar a resposta para outra pessoa não ajuda.
10. **Limites**: N jogadas por jogo por dia, rate limit por minuto, nível de confiança mínimo;
   bots, staged, suspensos e silenciados não jogam.
11. **Parâmetros do cliente são ignorados**: enviar `payout=9999` ou `result=won` não faz nada.
12. **Extrato imutável** (`mini_games_ledger_entries`): toda entrada e saída fica registrada
    para auditoria.

## Economia (para não "imprimir" pontos)

Retorno esperado por jogada de 5 pontos, com os valores padrão:

| Jogo | Retorno médio | Margem |
|---|---|---|
| Pedra, Papel, Tesoura | 4,67 | ~7% |
| Rocket | ≤ 4,85 (qualquer estratégia) | ≥ 3% |
| Roleta | 4,70 | ~6% |
| Palavra do Dia | positiva para quem acerta | até 5×/dia (`mini_games_word_plays_per_day`), é recompensa de habilidade |
| Raspou, ganhou | 4,70 | ~6% |
| Rabisco | positiva para quem acerta (até +45 por desenho, +450 por dia) | controle com `mini_games_draw_plays_per_day` e `mini_games_draw_rewards` |

Probabilidades da raspadinha (padrão): Nada 82,82% · 20 pts 15% · 50 pts 1,6% · 100 pts 0,5% · 500 pts 0,08%.
Ajuste em `mini_games_scratch_prizes` e confira `DiscourseMiniGames::Games::ScratchCard.expected_value`.

Os desenhos do Rabisco ficam em `lib/discourse_mini_games/games/drawings.rb` (100 no total). Um desenho só
volta para a mesma pessoa depois de outros 90, ou seja, uns 9 dias com 10 por dia. Quanto mais desenhos, mais difícil decorar as respostas.

Probabilidades da roleta (padrão): Nada 25% · 1 pt 25% · 5 pts 38,9% · 10 pts 10% · 100 pts 1% · 500 pts 0,1%.
As chances aparecem na tela para o jogador. Ajuste em `mini_games_wheel_prizes`.

> Se os 500 pontos tiverem probabilidade alta demais, a roleta vira uma máquina de criar
> pontos. Confira `DiscourseMiniGames::Games::PrizeWheel.expected_value` no console após mudar.

## Testes

```bash
LOAD_PLUGINS=1 bin/rspec plugins/discourse-mini-games/spec
```
