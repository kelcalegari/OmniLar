// Função ai-models: o painel /admin escolhe o modelo da IA (migration 0131).
//
// Ações (corpo JSON com "action"), todas só para administradores:
// - get   { refresh? }                    → escolha atual, lista de modelos do
//                                           Google (cache de 12 h; refresh força
//                                           buscar de novo) e o último aviso de
//                                           troca automática.
// - save  { defaultModel, featureModels } → grava a escolha. Só aceita modelos
//                                           que estão na lista atual do Google.
// - test  { model }                       → manda um pedido curto ao modelo e diz
//                                           se respondeu e em quanto tempo.
//
// Usa a chave do app (GEMINI_API_KEY): a lista é a dos modelos que essa chave
// pode usar. Nenhum segredo novo é necessário.
import { serve } from 'https://deno.land/std@0.168.0/http/server.ts';
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.39.8';
import { corsHeaders } from '../_shared/cors.ts';
import { HttpError } from '../_shared/auth.ts';
import { DEFAULT_GEMINI_MODEL } from '../_shared/ai_provider.ts';
import { fetchGeminiModels, type GeminiModelInfo } from '../_shared/ai_models.ts';
import { AI_FEATURES, type AiFeature } from '../_shared/ai_models.ts';

const CACHE_MS = 12 * 3600 * 1000;

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  });
}

serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });

  const supabaseUrl = Deno.env.get('SUPABASE_URL') || '';
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY') || '';
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') || '';
  const apiKey = Deno.env.get('GEMINI_API_KEY') || '';
  const service = createClient(supabaseUrl, serviceKey, { auth: { persistSession: false } });

  try {
    const token = (req.headers.get('Authorization') || '').replace(/^Bearer\s+/i, '').trim();
    if (!token) throw new HttpError(401, 'Faça login de novo.');
    const userClient = createClient(supabaseUrl, anonKey, {
      global: { headers: { Authorization: `Bearer ${token}` } },
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: userData, error: userError } = await userClient.auth.getUser(token);
    if (userError || !userData?.user) throw new HttpError(401, 'Sessão inválida ou expirada. Entre de novo.');
    const { data: isAdmin } = await userClient.rpc('is_platform_admin');
    if (isAdmin !== true) throw new HttpError(403, 'Acesso restrito à administração do Omni Lar.');

    const body = await req.json().catch(() => ({}));
    const action = String(body?.action ?? 'get');

    // Lido com o JWT do admin: a função do banco confere o acesso de novo
    const { data: settings, error: settingsError } = await userClient.rpc('admin_get_ai_settings');
    if (settingsError) throw new Error(settingsError.message);

    const loadModels = async (force: boolean): Promise<{ models: GeminiModelInfo[]; fetchedAt: string | null; error?: string }> => {
      const cached = Array.isArray(settings?.models_cache) ? (settings.models_cache as GeminiModelInfo[]) : null;
      const cachedAt = settings?.models_fetched_at ? new Date(settings.models_fetched_at).getTime() : 0;
      if (!force && cached && cached.length > 0 && Date.now() - cachedAt < CACHE_MS) {
        return { models: cached, fetchedAt: settings.models_fetched_at };
      }
      if (!apiKey) return { models: cached ?? [], fetchedAt: settings?.models_fetched_at ?? null, error: 'A chave do app (GEMINI_API_KEY) não está configurada.' };
      try {
        const models = await fetchGeminiModels(apiKey);
        const fetchedAt = new Date().toISOString();
        await service.from('ai_settings').update({ models_cache: models, models_fetched_at: fetchedAt }).eq('id', true);
        return { models, fetchedAt };
      } catch (e) {
        console.error('ai-models: lista do Google falhou:', (e as Error)?.message ?? e);
        // Sem o Google, mostra a última lista guardada
        return {
          models: cached ?? [],
          fetchedAt: settings?.models_fetched_at ?? null,
          error: 'Não foi possível buscar a lista de modelos no Google agora.',
        };
      }
    };

    if (action === 'get') {
      const list = await loadModels(body?.refresh === true);
      return json({
        success: true,
        settings: {
          defaultModel: settings?.default_model ?? null,
          featureModels: settings?.feature_models ?? {},
          lastFallback: settings?.last_fallback ?? null,
          updatedAt: settings?.updated_at ?? null,
          updatedByName: settings?.updated_by_name ?? null,
        },
        codeDefaultModel: DEFAULT_GEMINI_MODEL,
        models: list.models,
        modelsFetchedAt: list.fetchedAt,
        modelsError: list.error ?? null,
      });
    }

    if (action === 'save') {
      const defaultModel = typeof body?.defaultModel === 'string' && body.defaultModel.trim() ? body.defaultModel.trim() : null;
      const featureModels: Partial<Record<AiFeature, string>> = {};
      const rawFeatures = body?.featureModels && typeof body.featureModels === 'object' ? body.featureModels : {};
      for (const [key, value] of Object.entries(rawFeatures)) {
        if (!(AI_FEATURES as readonly string[]).includes(key)) throw new HttpError(400, `Uso de IA desconhecido: ${key}`);
        if (typeof value === 'string' && value.trim()) featureModels[key as AiFeature] = value.trim();
      }

      // Só deixa gravar o que o Google oferece hoje (evita digitar um modelo que já saiu do ar)
      const chosen = [defaultModel, ...Object.values(featureModels)].filter((m): m is string => Boolean(m));
      if (chosen.length > 0) {
        let list = await loadModels(false);
        let ids = new Set(list.models.map((m) => m.id));
        if (chosen.some((m) => !ids.has(m))) {
          list = await loadModels(true);
          ids = new Set(list.models.map((m) => m.id));
        }
        const missing = chosen.filter((m) => !ids.has(m));
        if (missing.length > 0 && list.models.length > 0) {
          throw new HttpError(400, `O Google não oferece mais: ${missing.join(', ')}. Atualize a lista e escolha outro.`);
        }
      }

      const { error } = await userClient.rpc('admin_set_ai_settings', {
        p_default_model: defaultModel,
        p_feature_models: featureModels,
      });
      if (error) throw new HttpError(400, error.message);
      return json({ success: true });
    }

    if (action === 'test') {
      const model = typeof body?.model === 'string' ? body.model.trim() : '';
      if (!/^[a-z0-9][a-z0-9.\-]{1,79}$/.test(model)) throw new HttpError(400, 'Modelo inválido.');
      if (!apiKey) throw new HttpError(500, 'A chave do app (GEMINI_API_KEY) não está configurada.');
      const started = Date.now();
      const response = await fetch(
        `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent?key=${apiKey}`,
        {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            contents: [{ role: 'user', parts: [{ text: 'Responda apenas {"ok": true}' }] }],
            generationConfig: { responseMimeType: 'application/json', temperature: 0 },
          }),
        },
      );
      const elapsedMs = Date.now() - started;
      if (response.ok) return json({ success: true, ok: true, elapsedMs });
      const errorBody = await response.text();
      let message = `O modelo respondeu com erro ${response.status}.`;
      try {
        const parsed = JSON.parse(errorBody)?.error?.message;
        if (typeof parsed === 'string' && parsed) message = `${message} ${parsed}`;
      } catch (_) {
        // Corpo que não é JSON: fica a mensagem com o código
      }
      return json({ success: true, ok: false, elapsedMs, status: response.status, error: message.slice(0, 400) });
    }

    throw new HttpError(400, 'Ação inválida.');
  } catch (error: any) {
    if (error instanceof HttpError) return json({ success: false, error: error.message }, error.status);
    console.error('ai-models:', error?.message ?? error);
    return json({ success: false, error: 'Não foi possível carregar a configuração da IA agora.' }, 500);
  }
});
