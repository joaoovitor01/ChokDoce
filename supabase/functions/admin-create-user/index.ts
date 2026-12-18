import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const serviceClient = createClient(supabaseUrl, serviceRoleKey, {
  auth: { persistSession: false, autoRefreshToken: false },
});
const corsHeaders = {
  "Access-Control-Allow-Origin": "https://chokdoce.vercel.app",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Vary": "Origin",
};

function response(status: number, body: Record<string, unknown>) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

Deno.serve(async (request: Request) => {
  if (request.method === "OPTIONS")
    return new Response("ok", { headers: corsHeaders });
  if (request.method !== "POST")
    return response(405, { error: "Método não permitido." });

  const authorization = request.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer "))
    return response(401, { error: "Sessão administrativa obrigatória." });

  const callerClient = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: callerData, error: callerError } = await callerClient.auth.getUser();
  if (callerError || !callerData.user)
    return response(401, { error: "Sessão inválida ou expirada." });

  const { data: callerProfile, error: profileError } = await serviceClient
    .from("perfis_usuarios")
    .select("role,ativo")
    .eq("user_id", callerData.user.id)
    .maybeSingle();
  if (profileError)
    return response(500, { error: "Não foi possível validar o perfil administrativo." });
  if (!callerProfile?.ativo || callerProfile.role !== "administrador")
    return response(403, { error: "Somente administradores ativos podem criar usuários." });

  let input: {
    email?: string;
    password?: string;
    fullName?: string;
    role?: string;
  };
  try {
    input = await request.json();
  } catch {
    return response(400, { error: "Corpo da solicitação inválido." });
  }

  const email = input.email?.trim().toLowerCase() || "";
  const password = input.password || "";
  const fullName = input.fullName?.trim() || "";
  const role = input.role || "";
  if (
    !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) ||
    password.length < 8 ||
    fullName.length < 2 ||
    !["atendente", "gerente", "administrador"].includes(role)
  )
    return response(400, { error: "Informe e-mail, nome, senha e perfil válidos." });

  const { data: created, error: createError } =
    await serviceClient.auth.admin.createUser({
      email,
      password,
      email_confirm: true,
      user_metadata: { full_name: fullName },
    });
  if (createError)
    return response(400, { error: createError.message });
  if (!created.user)
    return response(500, { error: "O Supabase não retornou o usuário criado." });

  const { error: updateError } = await serviceClient
    .from("perfis_usuarios")
    .update({
      nome: fullName,
      email,
      role,
      ativo: true,
      must_change_password: true,
    })
    .eq("user_id", created.user.id);
  if (updateError) {
    return response(500, {
      error: `A conta Auth foi criada, mas o perfil não pôde ser configurado. O usuário permanece inativo para revisão manual: ${updateError.message}`,
      userId: created.user.id,
    });
  }

  return response(201, { userId: created.user.id, email });
});
