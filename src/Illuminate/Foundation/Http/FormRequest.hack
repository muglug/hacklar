namespace Illuminate\Foundation\Http;

use type Illuminate\Auth\Access\{
    AuthorizationDecision,
    AuthorizationException,
    Response,
};
use type Illuminate\Contracts\Validation\ValidatesWhenResolved;
use type Illuminate\Http\Request;
use type Illuminate\Validation\ValidatesWhenResolvedTrait;

abstract class FormRequest<+T> implements ValidatesWhenResolved<T> {
    use ValidatesWhenResolvedTrait<T>;

    public function validated(Request $request): Awaitable<T> {
        return $this->validateResolved($request);
    }

    public async function authorize(
        Request $_request,
    ): Awaitable<AuthorizationDecision> {
        return true;
    }

    protected async function passesAuthorization(
        Request $request,
    ): Awaitable<bool> {
        $decision = await $this->authorize($request);
        return $decision is Response
            ? $decision->authorize()->allowed()
            : $decision;
    }

    protected function failedAuthorization(Request $_request): noreturn {
        throw new AuthorizationException();
    }

    protected async function getValidatedData(Request $request): Awaitable<T> {
        return $this->validate($request);
    }

    abstract public function validate(Request $request): T;
}
