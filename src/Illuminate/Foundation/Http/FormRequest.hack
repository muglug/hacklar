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

/**
 * Laravel's form request. Form requests here take the request as an
 * argument and validate it with validate(). The ErrorBag, RedirectTo,
 * RedirectToRoute and StopOnFirstFailure class attributes are read when
 * the validator is built, as Laravel's configureFromAttributes() does,
 * searching the class and its parents; an attribute wins over the
 * property it stands for, where Laravel lets the nearer class decide.
 * FailOnUnknownFields is not ported: rules here are code in
 * validate(), not a dict whose keys name the known fields.
 */
abstract class FormRequest<+T> implements ValidatesWhenResolved<T> {
    use ValidatesWhenResolvedTrait<T>;

    protected ?string $errorBag = null;
    protected ?string $redirect = null;
    protected ?string $redirectRoute = null;
    protected bool $stopOnFirstFailure = false;
    private bool $configuredFromAttributes = false;

    // Configure the form request from class attributes.
    protected function configureFromAttributes(): void {
        if ($this->configuredFromAttributes) return;
        $this->configuredFromAttributes = true;
        if (
            $this->nearestAttribute(Attributes\StopOnFirstFailure::class)
                is nonnull
        )
            $this->stopOnFirstFailure = true;
        $redirect = $this->nearestAttribute(Attributes\RedirectTo::class);
        if ($redirect is nonnull) $this->redirect = $redirect->url;
        $route = $this->nearestAttribute(Attributes\RedirectToRoute::class);
        if ($route is nonnull) $this->redirectRoute = $route->route;
        $errorBag = $this->nearestAttribute(Attributes\ErrorBag::class);
        if ($errorBag is nonnull) $this->errorBag = $errorBag->name;
    }

    // The attribute declared on this request's class or its nearest parent.
    private function nearestAttribute<TAttribute as \HH\ClassAttribute>(
        class<TAttribute> $attribute,
    ): ?TAttribute {
        $reflection = new \ReflectionClass(static::class);
        while (true) {
            /* HAKANA_IGNORE[InvalidArgument] TAttribute is bounded by ClassAttribute; hh checks the call. */
            $found = $reflection->getAttributeClass($attribute);
            if ($found is nonnull) return $found;
            $parent = $reflection->getParentClass();
            if (!($parent is \ReflectionClass)) return null;
            $reflection = $parent;
        }
    }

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
        $this->configureFromAttributes();
        $errorBag = $this->errorBag;
        if ($errorBag is nonnull) $error = $error->errorBag($errorBag);
        $redirect = $this->getRedirectUrl($request);
        if ($redirect is nonnull) $error = $error->redirectTo($redirect);
        throw $error;
    }

    protected function getRedirectUrl(Request $_request): ?string {
        $this->configureFromAttributes();
        $route = $this->redirectRoute;
        if ($this->redirect is null && $route is nonnull) {
            $container = \Illuminate\Container\Container::getInstance();
            return $container->get<\Illuminate\Routing\UrlGenerator>()
                ->route(
                    $container->get<\Illuminate\Foundation\Application>()
                        ->router(),
                    $route,
                );
        }
        return $this->redirect;
    }

    public function validationData(Request $request): dict<arraykey, mixed> {
        return $request->all();
    }

    protected function getValidatorInstance(Request $request): Validator {
        $this->configureFromAttributes();
        $precognitive = $request->isPrecognitive();
        $validator = (new Validator(null, $this->validationData($request)))
            ->setPrecognitiveFields(
                $precognitive ? $request->precognitiveFields() : null,
            )
            ->stopOnFirstFailure($this->stopOnFirstFailure);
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
