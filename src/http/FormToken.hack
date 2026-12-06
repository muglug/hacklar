namespace Lara;

abstract final class FormToken {
  public static function issue(Request $request): string {
    $session = $request->session as nonnull;
    $token = self::current($request);
    if ($token is null) {
      $token = \bin2hex(\HH\Lib\SecureRandom\string(32)) as string;
      $session->put('auth.form_token', $token);
    }
    return $token;
  }
  public static function current(Request $request): ?string {
    $token = $request->session?->get('auth.form_token');
    return $token is string ? $token : null;
  }
  public static function clear(Request $request): void {
    $request->session?->forget('auth.form_token');
  }
  public static function verify(Request $request): void {
    $known = self::current($request);
    if ($known is null || !CsrfProtection::matches($request, $known))
      throw new HttpError(403, 'Invalid form token');
  }
}
