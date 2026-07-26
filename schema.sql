-- ============================================================
-- STUDIO IZA TEIXEIRA — SCHEMA SUPABASE
-- Execute este arquivo inteiro em: Supabase > SQL Editor > New query > Run
-- ============================================================

create extension if not exists "pgcrypto";

-- ------------------------------------------------------------
-- 1) SERVIÇOS (o que aparece na seção "Nossos serviços")
-- ------------------------------------------------------------
create table if not exists services (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  duration_minutes int not null default 60,
  price numeric(10,2) not null default 0,
  icon text default '✨',
  active boolean not null default true,
  created_at timestamptz not null default now()
);

-- ------------------------------------------------------------
-- 2) HORÁRIO DE FUNCIONAMENTO (usado para gerar os horários disponíveis)
-- weekday: 0 = domingo, 1 = segunda ... 6 = sábado
-- ------------------------------------------------------------
create table if not exists business_hours (
  id serial primary key,
  weekday int not null unique check (weekday between 0 and 6),
  open_time time,
  close_time time,
  is_closed boolean not null default false
);

insert into business_hours (weekday, open_time, close_time, is_closed) values
  (0, null, null, true),         -- domingo: fechado
  (1, '09:00', '19:00', false),  -- segunda
  (2, '09:00', '19:00', false),  -- terça
  (3, '09:00', '19:00', false),  -- quarta
  (4, '09:00', '19:00', false),  -- quinta
  (5, '09:00', '19:00', false),  -- sexta
  (6, '09:00', '14:00', false)   -- sábado
on conflict (weekday) do nothing;

-- ------------------------------------------------------------
-- 3) AGENDAMENTOS
-- ------------------------------------------------------------
create table if not exists appointments (
  id uuid primary key default gen_random_uuid(),
  service_id uuid references services(id),
  client_name text not null,
  client_phone text not null,
  appointment_date date not null,
  start_time time not null,
  end_time time not null,
  status text not null default 'pendente'
    check (status in ('pendente','confirmado','concluido','cancelado')),
  notes text,
  created_at timestamptz not null default now()
);

create index if not exists idx_appointments_date on appointments (appointment_date);

-- Pagamento (Pix manual): a cliente paga por fora e a Iza confirma no painel
alter table appointments add column if not exists payment_method text not null default 'pix';
alter table appointments add column if not exists payment_status text not null default 'aguardando'
  check (payment_status in ('aguardando','pago'));

-- Função pública e segura: devolve SOMENTE os horários já ocupados de um dia
-- (não expõe nome/telefone do cliente). É isso que o site usa para montar
-- o calendário de horários disponíveis.
create or replace function get_busy_slots(p_date date)
returns table (start_time time, end_time time)
language sql
security definer
set search_path = public
as $$
  select start_time, end_time
  from appointments
  where appointment_date = p_date
    and status in ('pendente','confirmado','concluido');
$$;

grant execute on function get_busy_slots(date) to anon, authenticated;

-- ------------------------------------------------------------
-- 4) PRODUTOS (loja)
-- ------------------------------------------------------------
create table if not exists products (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  description text,
  price numeric(10,2) not null default 0,
  stock_quantity int not null default 0,
  image_url text,
  active boolean not null default true,
  created_at timestamptz not null default now()
);

-- ------------------------------------------------------------
-- 5) COMPRAS / ESTOQUE (o quanto a Iza investiu em produtos)
-- ------------------------------------------------------------
create table if not exists product_purchases (
  id uuid primary key default gen_random_uuid(),
  product_id uuid references products(id) on delete set null,
  quantity int not null check (quantity > 0),
  unit_cost numeric(10,2) not null check (unit_cost >= 0),
  total_cost numeric(10,2) generated always as (quantity * unit_cost) stored,
  purchase_date date not null default current_date,
  supplier text,
  notes text,
  created_at timestamptz not null default now()
);

-- ------------------------------------------------------------
-- 6) VENDAS DE PRODUTOS
-- status: 'pendente' = pedido feito no site, ainda não confirmado
--         'concluida' = venda confirmada (conta no faturamento e baixa estoque)
--         'cancelada' = pedido cancelado
-- ------------------------------------------------------------
create table if not exists product_sales (
  id uuid primary key default gen_random_uuid(),
  product_id uuid references products(id) on delete set null,
  quantity int not null check (quantity > 0),
  unit_price numeric(10,2) not null check (unit_price >= 0),
  total_price numeric(10,2) generated always as (quantity * unit_price) stored,
  sale_date date not null default current_date,
  client_name text,
  client_phone text,
  status text not null default 'pendente'
    check (status in ('pendente','concluida','cancelada')),
  payment_method text not null default 'pix',
  payment_status text not null default 'aguardando'
    check (payment_status in ('aguardando','pago')),
  notes text,
  created_at timestamptz not null default now()
);

-- Dá baixa no estoque automaticamente quando uma venda passa a "concluida"
create or replace function handle_product_sale_completed()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.status = 'concluida' and (old.status is distinct from 'concluida') then
    update products set stock_quantity = stock_quantity - new.quantity
    where id = new.product_id;
  end if;
  if old.status = 'concluida' and new.status <> 'concluida' then
    update products set stock_quantity = stock_quantity + new.quantity
    where id = new.product_id;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_product_sale_completed on product_sales;
create trigger trg_product_sale_completed
  after update on product_sales
  for each row execute function handle_product_sale_completed();

-- Aumenta o estoque automaticamente quando uma compra é registrada
create or replace function handle_product_purchase_insert()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  update products set stock_quantity = stock_quantity + new.quantity
  where id = new.product_id;
  return new;
end;
$$;

drop trigger if exists trg_product_purchase_insert on product_purchases;
create trigger trg_product_purchase_insert
  after insert on product_purchases
  for each row execute function handle_product_purchase_insert();

-- ============================================================
-- SEGURANÇA (Row Level Security)
-- Regra geral: qualquer pessoa (anon) pode LER serviços/produtos ativos
-- e CRIAR agendamentos/pedidos. Só a Iza (usuária autenticada) pode
-- ver e editar tudo, incluindo dados financeiros.
-- ============================================================

alter table services enable row level security;
alter table business_hours enable row level security;
alter table appointments enable row level security;
alter table products enable row level security;
alter table product_purchases enable row level security;
alter table product_sales enable row level security;

-- SERVICES
create policy "publico le servicos ativos" on services
  for select to anon using (active = true);
create policy "admin gerencia servicos" on services
  for all to authenticated using (true) with check (true);

-- BUSINESS HOURS
create policy "publico le horario funcionamento" on business_hours
  for select to anon using (true);
create policy "admin gerencia horario" on business_hours
  for all to authenticated using (true) with check (true);

-- APPOINTMENTS
create policy "publico cria agendamento" on appointments
  for insert to anon with check (status = 'pendente');
create policy "admin ve e gerencia agendamentos" on appointments
  for all to authenticated using (true) with check (true);

-- PRODUCTS
create policy "publico le produtos ativos" on products
  for select to anon using (active = true);
create policy "admin gerencia produtos" on products
  for all to authenticated using (true) with check (true);

-- PRODUCT PURCHASES (somente admin, nunca público)
create policy "admin gerencia compras" on product_purchases
  for all to authenticated using (true) with check (true);

-- PRODUCT SALES
create policy "publico cria pedido de produto" on product_sales
  for insert to anon with check (status = 'pendente');
create policy "admin ve e gerencia vendas" on product_sales
  for all to authenticated using (true) with check (true);

-- ============================================================
-- DADOS DE EXEMPLO (pode apagar/editar depois pelo painel admin)
-- ============================================================
insert into services (name, duration_minutes, price, icon) values
  ('Limpeza de pele', 50, 120.00, '💧'),
  ('Massagem modeladora', 60, 150.00, '💆'),
  ('Design de sobrancelhas', 30, 60.00, '✨'),
  ('Drenagem linfática', 45, 130.00, '🌿')
on conflict do nothing;

insert into products (name, description, price, stock_quantity) values
  ('Sérum facial', 'Sérum facial de uso diário', 89.90, 10),
  ('Óleo corporal', 'Óleo hidratante para o corpo', 64.90, 10),
  ('Creme hidratante', 'Creme hidratante facial', 72.90, 10)
on conflict do nothing;

-- ============================================================
-- REALTIME: necessário para o painel avisar a Iza na hora
-- (som + aviso na tela) quando chega um agendamento ou pedido novo.
-- ============================================================
alter publication supabase_realtime add table appointments;
alter publication supabase_realtime add table product_sales;
