CREATE OR REPLACE FUNCTION public.handle_new_auth_profile()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  profile_name text;
BEGIN
  profile_name := coalesce(
    nullif(btrim(NEW.raw_user_meta_data ->> 'full_name'), ''),
    nullif(btrim(NEW.raw_user_meta_data ->> 'name'), '')
  );

  INSERT INTO public.profiles (id, full_name, is_public, onboarding_completed)
  VALUES (NEW.id, profile_name, false, false)
  ON CONFLICT (id) DO NOTHING;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.handle_new_auth_profile() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS auth_user_profile_created ON auth.users;
CREATE TRIGGER auth_user_profile_created
  AFTER INSERT ON auth.users
  FOR EACH ROW
  EXECUTE FUNCTION public.handle_new_auth_profile();

WITH missing_profiles AS (
  SELECT
    users.id,
    coalesce(
      nullif(btrim(users.raw_user_meta_data ->> 'full_name'), ''),
      nullif(btrim(users.raw_user_meta_data ->> 'name'), '')
    ) AS full_name
  FROM auth.users AS users
  LEFT JOIN public.profiles AS profiles ON profiles.id = users.id
  WHERE profiles.id IS NULL
)
INSERT INTO public.profiles (id, full_name, is_public, onboarding_completed)
SELECT id, full_name, false, false
FROM missing_profiles
ON CONFLICT (id) DO NOTHING;

DROP POLICY IF EXISTS "public profiles readable" ON public.profiles;
DROP POLICY IF EXISTS "own profile readable" ON public.profiles;
DROP POLICY IF EXISTS "Public profiles and own profile are readable" ON public.profiles;
CREATE POLICY "Public profiles and own profile are readable"
  ON public.profiles
  FOR SELECT
  TO anon, authenticated
  USING (
    (is_public IS TRUE AND onboarding_completed IS TRUE)
    OR id = (SELECT auth.uid())
  );

CREATE OR REPLACE VIEW public.member_badges AS
  SELECT members.user_id, members.founding_number
  FROM public.elite_members AS members
  JOIN public.profiles AS profiles ON profiles.id = members.user_id
  WHERE profiles.is_public IS TRUE
    AND profiles.onboarding_completed IS TRUE;

NOTIFY pgrst, 'reload schema';
