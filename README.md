# Ambienta-Polo 2.0

Acompanhamento de alunos ingressantes e cobrança para polos EAD.

- `index.html`: o site (login com Google, Ambientação). Publicado pelo GitHub Pages.
- `banco/schema.sql`: estrutura do banco no Supabase, com as regras de acesso (RLS).

Nenhum dado de aluno ou da equipe fica neste repositório. A chave que aparece no `index.html`
é a chave pública do Supabase: sem o login de alguém da equipe, ela não enxerga nada.
