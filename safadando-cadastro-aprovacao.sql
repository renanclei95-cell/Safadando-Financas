-- SAFADANDO FINANCAS: cadastro com aprovacao do administrador
-- Execute este script no Supabase > Editor SQL.

ALTER TABLE public.profiles
ADD COLUMN IF NOT EXISTS approved BOOLEAN NOT NULL DEFAULT false;

CREATE OR REPLACE FUNCTION public.handle_new_safadando_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  INSERT INTO public.profiles
    (id, username, role, admin_no, color, blocked, limite, approved)
  VALUES
    (
      NEW.id,
      COALESCE(NULLIF(NEW.raw_user_meta_data->>'username', ''), split_part(COALESCE(NEW.email, ''), '@', 1)),
      'member',
      NULL,
      COALESCE(NULLIF(NEW.raw_user_meta_data->>'color', ''), 'Azul'),
      false,
      NULL,
      false
    )
  ON CONFLICT (id) DO NOTHING;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS on_auth_user_created_safadando ON auth.users;
CREATE TRIGGER on_auth_user_created_safadando
AFTER INSERT ON auth.users
FOR EACH ROW
EXECUTE FUNCTION public.handle_new_safadando_user();

-- Mantem os administradores ja cadastrados liberados.
UPDATE public.profiles
SET approved = true
WHERE role = 'admin';

SELECT username, role, admin_no, approved
FROM public.profiles
ORDER BY role, admin_no;
