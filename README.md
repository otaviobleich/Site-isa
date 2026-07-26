# Studio Iza Teixeira — Site + Painel com Supabase

## Estrutura dos arquivos

```
/index.html            → site público (serviços, agendamento, loja)
/config.js              → chaves do Supabase + Pix (usado pelos dois sistemas)
/robots.txt             → impede que o Google indexe a pasta do painel
/painel-iza/index.html  → painel privado da Iza (login obrigatório)
/schema.sql             → script para criar tudo no banco (rodar uma vez só)
```

Suba essa estrutura exatamente assim (pastas preservadas) no seu servidor. O site público fica em:
`seudominio.com`
E o painel fica em uma URL separada, não divulgada:
`seudominio.com/painel-iza/`

## Passo a passo

1. **Criar o projeto no Supabase**
   Crie uma conta em supabase.com e um novo projeto (grátis).

2. **Rodar o schema.sql**
   No painel do Supabase, vá em **SQL Editor > New query**, cole todo o conteúdo de `schema.sql` e clique em **Run**. Isso cria as tabelas, as regras de segurança, o Realtime (para os avisos) e já deixa os serviços/produtos de exemplo cadastrados (edite tudo depois pelo painel).

3. **Pegar as chaves do projeto**
   Em **Project Settings > API**, copie a **Project URL** e a **anon public key**.

4. **Preencher o config.js**
   Abra `config.js` e preencha:
   - `SUPABASE_URL` e `SUPABASE_ANON_KEY` (do passo 3)
   - `STUDIO_PIX_KEY` — a chave Pix da Iza (CPF, celular, e-mail ou chave aleatória)
   - `STUDIO_PIX_NAME` — nome que aparece no Pix
   - `STUDIO_WHATSAPP_DISPLAY` — WhatsApp para onde a cliente manda o comprovante

5. **Criar o login da Iza**
   No painel do Supabase, vá em **Authentication > Users > Add user**, crie um e-mail e senha para ela. É esse login que ela vai usar em `painel-iza/index.html`.

6. **Publicar os arquivos**
   Coloque `index.html`, `config.js` e `robots.txt` na raiz do site, e a pasta `painel-iza` dentro dela — junto com as fotos que já eram referenciadas no site (foto-recepcao.jpg, etc.).

## Segurança do painel
O painel fica em uma URL não divulgada (`/painel-iza/`) e o `robots.txt` impede que buscadores a listem. Mesmo assim, a segurança de verdade vem do login (Supabase Auth) e das regras do banco (RLS): sem a senha da Iza, ninguém consegue ler ou editar agendamentos, vendas, produtos ou compras — mesmo que descubra o endereço.

## Como funciona o pagamento (Pix manual)
- Depois que a cliente agenda um horário ou faz um pedido de produto no site, aparece na hora a chave Pix da Iza e o valor a pagar, com instrução de mandar o comprovante pelo WhatsApp.
- O pagamento **não é automático** — a cliente paga por fora (Pix manual) e a Iza confirma o recebimento no painel, clicando em "marcar como pago" na linha do agendamento ou da venda.
- Isso é só um controle interno pra Iza saber quem já pagou; não trava nem libera o agendamento sozinho — quem decide confirmar o atendimento continua sendo ela, mudando o status pra "confirmado"/"concluído".
- Se no futuro ela quiser cobrança automática (QR Code que confirma sozinho), dá pra integrar um provedor de Pix como Mercado Pago ou Efí — é um projeto à parte, com taxa por transação.

## Aviso de novos pedidos no painel
Enquanto a Iza estiver com o painel aberto no navegador, ela recebe um aviso na hora (som + card no canto da tela) sempre que:
- uma cliente marca um horário pelo site;
- uma cliente faz um pedido de produto pelo site.

Os itens **Agendamentos** e **Vendas** do menu também mostram um número (badge) com a quantidade de pedidos "pendentes" aguardando confirmação.

**Importante:** esse aviso só funciona com a aba do painel aberta (é uma notificação "dentro do app", não um push que chega com o navegador fechado ou o celular bloqueado). Se mais pra frente ela quiser receber isso por e-mail ou WhatsApp mesmo com o painel fechado, dá para adicionar depois.

## Como funciona no dia a dia

- **Cliente agenda pelo site** → vira um agendamento "pendente" → aparece a chave Pix pra cliente pagar → a Iza vê o aviso no painel, confere o pagamento e clica em "marcar como pago" → confirma o horário ("confirmado") → depois do atendimento, marca como "concluído".
- **Cliente compra um produto no site** → vira um pedido "pendente" em Vendas → aparece a chave Pix pra cliente pagar → a Iza confirma o pagamento e muda o status para "concluída" (só aí conta no faturamento e desconta do estoque) ou "cancelada".
- **Venda feita pessoalmente no studio** (sem passar pelo site) → a Iza registra direto na aba Vendas, já como concluída e paga.
- **Compra de produtos para revender** → a Iza registra em Compras/Estoque (produto, quantidade, custo, fornecedor). Isso soma automaticamente ao estoque do produto.
- **Dashboard** → mostra, por mês: quantos atendimentos concluídos, quanto entrou de serviços, quanto entrou de produtos, quanto foi investido em compras, e o lucro final.
