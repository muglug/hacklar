namespace Illuminate\Foundation\Http;

use type Illuminate\Auth\Access\{
    AuthorizationDecision,
    AuthorizationException,
    Response,
};
use type Illuminate\Contracts\Validation\ValidatesWhenResolved;
use type Illuminate\Foundation\Precognition;
use type Illuminate\Http\Request;
use type Illuminate\Validation\ValidatesWhenResolvedTrait;
use type Illuminate\Validation\{
    AfterValidationCallback,
    ValidationException,
    Validator,
};

abstract class FormRequest<+T> implements ValidatesWhenResolved<T> {
    use ValidatesWhenResolvedTrait<T>;

    protected ?string $errorBag = null;
    protected ?string $redirect = null;
    protected bool $stopOnFirstFailure = false;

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

    protected function failedValidation(
        Request $request,
        ValidationException $error,
    ): noreturn {
        $errorBag = $this->errorBag;
        if ($errorBag is nonnull) $error = $error->errorBag($errorBag);
        $redirect = $this->getRedirectUrl($request);
        if ($redirect is nonnull) $error = $error->redirectTo($redirect);
        throw $error;
    }

    protected function getRedirectUrl(Request $_request): ?string {
        return $this->redirect;
    }

    public function validationData(Request $request): dict<arraykey, mixed> {
        return $request->all();
    }

    protected function getValidatorInstance(Request $request): Validator {
        $precognitive = $request->isPrecognitive();
        $validator = (
            new Validator(
                null,
                $this->validationData($request),
                $precognitive ? $request->precognitiveFields() : null,
            )
        )->stopOnFirstFailure($this->stopOnFirstFailure);
        // As Laravel's validation Factory sets it.
        $validator->excludeUnvalidatedArrayKeys = true;
        $this->withValidator($request, $validator);
        $validator = $validator->after($this->after($request, $validator));
        return $precognitive
            ? $validator->after(Precognition::afterValidationHook($request))
            : $validator;
    }

    protected function withValidator(
        Request $_request,
        Validator $_validator,
    ): void {}

    protected function after(
        Request $_request,
        Validator $_validator,
    ): vec<AfterValidationCallback> {
        return vec[];
    }

    protected async function getValidatedData(Request $request): Awaitable<T> {
        return $this->validate($request);
    }

    abstract public function validate(Request $request): T;
}
