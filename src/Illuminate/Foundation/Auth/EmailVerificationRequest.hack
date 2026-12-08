namespace Illuminate\Foundation\Auth;

use type Illuminate\Auth\Access\AuthorizationDecision;
use type Illuminate\Auth\Events\Verified;
use type Illuminate\Contracts\Auth\{Authenticatable, MustVerifyEmail};
use type Illuminate\Events\Dispatcher;
use type Illuminate\Http\Request;

/**
 * Laravel's email verification request: the signed /email/verify/{id}/{hash}
 * route is authorized when {id} is the user's identifier and {hash} the
 * SHA-1 of their verification address. Form requests here take the
 * request as an argument, so authorize() and fulfill() do too. The user
 * must be Authenticatable and MustVerifyEmail, and its identifier stands
 * for Laravel's getKey(). Verified is dispatched through the given typed
 * dispatcher, where Laravel uses the event() helper.
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's request is extensible. */
class EmailVerificationRequest
    extends \Illuminate\Foundation\Http\FormRequest<dict<arraykey, mixed>> {
    public function __construct(
        private ?Dispatcher<Verified<MustVerifyEmail>> $events = null,
    ) {}

    // Determine if the user is authorized to make this request.
    <<__Override>>
    public async function authorize(
        Request $request,
    ): Awaitable<AuthorizationDecision> {
        $user = $request->user<MustVerifyEmail>();
        if (!($user is Authenticatable)) return false;
        $route = $request->route();

        if (
            !\hash_equals(
                $user->getAuthIdentifier(),
                (string)($route?->originalParameter('id') ?? ''),
            )
        ) return false;

        if (
            !\hash_equals(
                (string)\sha1($user->getEmailForVerification()),
                (string)($route?->originalParameter('hash') ?? ''),
            )
        ) return false;

        return true;
    }

    // Get the validation rules that apply to the request.
    public function rules(): dict<string, mixed> {
        return dict[];
    }

    <<__Override>>
    public function validate(Request $_request): dict<arraykey, mixed> {
        return dict[];
    }

    // Fulfill the email verification request.
    public async function fulfill(Request $request): Awaitable<void> {
        $user = $request->user<MustVerifyEmail>();
        if ($user is null || $user->hasVerifiedEmail()) return;
        await $user->markEmailAsVerified();
        await $this->events?->dispatch(new Verified<MustVerifyEmail>($user));
    }
}
