namespace Hacklar;
abstract final class FormToken {
    public static function issue(\Illuminate\Http\Request $request): string {
        $session = $request->session as nonnull;
        $token = $session->token();
        if ($token is null) {
            $session->regenerateToken();
            $token = $session->token() as nonnull;
        }
        return $token;
    }
    public static function current(\Illuminate\Http\Request $request): ?string {
        return $request->session?->token();
    }
    public static function clear(\Illuminate\Http\Request $request): void {
        $request->session?->regenerateToken();
    }
    public static function verify(\Illuminate\Http\Request $request): void {
        $known = self::current($request);
        if (
            $known is null ||
            !\Illuminate\Foundation\Http\Middleware\PreventRequestForgery::matches(
                $request,
                $known,
            )
        )
            throw new \Hacklar\HttpError(403, 'Invalid form token');
    }
}
