-- v1.165 : un envoi au CRM national lancé sur un appareil ne peut pas être relancé d'un autre
-- tant que le national n'a pas répondu. Le verrou tombe seul au bout de 10 minutes (envoi interrompu).
alter table public.adhesions add column if not exists envoi_verrou jsonb;

create or replace function public.cap_adhesion_envoi_verrou(p_id uuid, p_action text, p_appareil text, p_nom text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare a public.adhesions%rowtype; v jsonb; n int;
begin
  if auth.uid() is null or cap_role() is null or cap_role() = 'visiteur' then
    raise exception 'Accès refusé';
  end if;
  select * into a from public.adhesions where id = p_id;
  if not found or not cap_peut_voir_adhesion(a.ref, a.membre_id) then
    raise exception 'Demande introuvable';
  end if;
  if coalesce(length(p_appareil), 0) < 6 then raise exception 'Appareil manquant'; end if;

  if p_action = 'lacher' then
    update public.adhesions set envoi_verrou = null
      where id = p_id and envoi_verrou->>'appareil' = p_appareil;
    return jsonb_build_object('ok', true);
  end if;

  if p_action = 'prendre' then
    v := jsonb_build_object('le', now(), 'par', auth.uid(), 'nom', left(coalesce(p_nom, ''), 60), 'appareil', p_appareil);
    update public.adhesions set envoi_verrou = v
      where id = p_id
        and (envoi_verrou is null
          or (envoi_verrou->>'le')::timestamptz < now() - interval '10 minutes'
          or envoi_verrou->>'appareil' = p_appareil);
    get diagnostics n = row_count;
    if n = 1 then return jsonb_build_object('ok', true); end if;
    select envoi_verrou into v from public.adhesions where id = p_id;
    return jsonb_build_object('ok', false, 'nom', v->>'nom', 'le', v->>'le');
  end if;

  raise exception 'Action inconnue';
end $$;
