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
 * Laravel's form request. Laravel's FormRequest extends Request and is
 * built per request with createFrom(). Here a form request wraps the
 * request it validates instead, and the request's methods are forwarded
 * by the generated ForwardsRequestCalls trait (bin/request-forwarding),
 * so $this->input('name'), $this->user() and $this->merge([...]) work
 * inside the form request as in Laravel. Wrapping was chosen over making
 * Request extensible because:
 * - a form request is registered with its route as a typed validator
 *   object built with its own dependencies (EmailVerificationRequest's
 *   dispatcher, a test's recorder), while a Request is built by
 *   capture()/create() from transport state. A subclass would need
 *   <<__ConsistentConstruct>> on Request so createFrom() could make
 *   `new static`, which rules out constructor dependencies on form
 *   requests, and per-request construction in the router;
 * - Request stays final, so its private transport state and helpers
 *   keep one implementation.
 * validateResolved() binds the request first; Router::postForm() clones
 * the registered form request for each request, so concurrent requests
 * never share one. The hooks still take the request as an argument as
 * well. The request's protected helpers (getInputSource,
 * mergeFilesWithInput, isValidFile, retrieveItem, filterFiles,
 * convertUploadedFiles, shouldValidatePrecognitiveAttribute) cannot be
 * forwarded across objects, and capture()/createFromBase() build plain
 * requests; a form request is created from one with createFrom().
 * Laravel's InteractsWithModels and the magic accessors and macros are
 * not ported.
 *
 * Form requests validate the request with validate(). The ErrorBag, RedirectTo,
 * RedirectToRoute and StopOnFirstFailure class attributes are read when
 * the validator is built, as Laravel's configureFromAttributes() does,
 * searching the class and its parents; an attribute wins over the
 * property it stands for, where Laravel lets the nearer class decide.
 * FailOnUnknownFields is not ported: rules here are code in
 * validate(), not a dict whose keys name the known fields.
 */
abstract class FormRequest<+T>
    implements ValidatesWhenResolved<T>, \HackCompat\Support\InteractsWithData {
    use ValidatesWhenResolvedTrait<T>;
    use \Illuminate\Support\Traits\InteractsWithData;
    use \Illuminate\Support\Traits\Conditionable;
    use \HackCompat\Foundation\Http\ForwardsRequestCalls;

    private ?Request $request = null;
    private ?Validator $validator = null;
    protected ?\Illuminate\Container\Container $container = null;
    protected ?\Illuminate\Routing\Redirector $redirector = null;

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

    // The request this form request wraps.
    public function request(): Request {
        $request = $this->request;
        if ($request is null) {
            throw new \LogicException(
                'The form request has not been given a request.',
            );
        }
        return $request;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function setRequest(Request $request): this {
        $this->request = $request;
        return $this;
    }

    // Laravel's Request::createFrom($from, $to) for a form request: $to
    // wraps a copy of $from.
    public static function createFrom<TForm as FormRequest<mixed>>(
        Request $from,
        TForm $to,
    ): TForm {
        $to->setRequest(Request::createFrom($from));
        return $to;
    }

    // InteractsWithData reads the wrapped request's input.
    protected function data(
        ?arraykey $key = null,
        mixed $default = null,
    ): mixed {
        return $this->request()->input($key, $default);
    }

    // The trait's validateResolved(), binding the request first.
    public async function validateResolved(Request $request): Awaitable<T> {
        $this->setRequest($request);
        $this->prepareForValidation($request);
        if (!await $this->passesAuthorization($request))
            $this->failedAuthorization($request);
        try {
            $validated = await $this->getValidatedData($request);
        } catch (ValidationException $error) {
            $this->failedValidation($request, $error);
        }
        $this->passedValidation($request);
        return $validated;
    }

    public function validated(Request $request): Awaitable<T> {
        return $this->validateResolved($request);
    }

    // Custom messages for the validator's errors.
    public function messages(): dict<string, string> {
        return dict[];
    }

    // Custom attribute names for the validator's errors.
    public function attributes(): dict<string, string> {
        return dict[];
    }

    // Set the validator instance getValidatorInstance() returns.
    public function setValidator(Validator $validator): this {
        $this->validator = $validator;
        return $this;
    }

    // Set the redirector; getRedirectUrl() uses its URL generator.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setRedirector(
        \Illuminate\Routing\Redirector $redirector,
    ): this {
        $this->redirector = $redirector;
        return $this;
    }

    // Set the container; getRedirectUrl() resolves the URL generator and
    // router from it, else from the global container.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setContainer(
        \Illuminate\Container\Container $container,
    ): this {
        $this->container = $container;
        return $this;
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
            $container = $this->container ??
                \Illuminate\Container\Container::getInstance();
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

    // The validator for the request: the one setValidator() gave, else a
    // new one. Laravel keeps the one it builds; a form request here may
    // validate several requests, so each gets its own.
    protected function getValidatorInstance(Request $request): Validator {
        $validator = $this->validator;
        if ($validator is nonnull) return $validator;
        $this->configureFromAttributes();
        $precognitive = $request->isPrecognitive();
        $validator = $this->createDefaultValidator($request)
            ->setPrecognitiveFields(
                $precognitive ? $request->precognitiveFields() : null,
            )
            ->stopOnFirstFailure($this->stopOnFirstFailure);
        // As Laravel's validation Factory sets it.
        $validator->excludeUnvalidatedArrayKeys = true;
        $this->withValidator($request, $validator);
        $validator = $validator->after($this->after($request, $validator));
        if ($precognitive)
            $validator =
                $validator->after(Precognition::afterValidationHook($request));
        return $validator;
    }

    // Laravel's createDefaultValidator(): the validation data with the
    // custom messages and attribute names. Rules are added in validate().
    protected function createDefaultValidator(Request $request): Validator {
        return new Validator(
            null,
            $this->validationData($request),
            dict[],
            $this->messages(),
            $this->attributes(),
        );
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
