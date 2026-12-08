namespace Illuminate\Foundation\Http;

use namespace HH\Lib\{C, Dict, Str, Vec};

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
 * InteractsWithModels takes the model's query where Laravel takes or
 * guesses the model class. The magic accessors and macros are not ported.
 *
 * Form requests validate the request with validate(). The ErrorBag, RedirectTo,
 * RedirectToRoute and StopOnFirstFailure class attributes are read when
 * the validator is built, as Laravel's configureFromAttributes() does,
 * searching the class and its parents; an attribute wins over the
 * property it stands for, where Laravel lets the nearer class decide.
 * FailOnUnknownFields and failOnUnknownFields() check the input against
 * the fields the validator has rules for when it runs, since rules here
 * are code in validate() rather than a rules() dict.
 */
abstract class FormRequest<+T>
    implements ValidatesWhenResolved<T>, \HackCompat\Support\InteractsWithData {
    use ValidatesWhenResolvedTrait<T>;
    use \Illuminate\Support\Traits\InteractsWithData;
    use \Illuminate\Foundation\Http\Concerns\InteractsWithModels;
    use \Illuminate\Support\Traits\Conditionable;
    use \HackCompat\Foundation\Http\ForwardsRequestCalls;

    private ?Request $request = null;
    private ?Validator $validator = null;
    protected ?\Illuminate\Contracts\Container\Container $container = null;
    protected ?\Illuminate\Routing\Redirector $redirector = null;

    protected ?string $errorBag = null;
    protected ?string $redirect = null;
    protected ?string $redirectRoute = null;
    protected bool $stopOnFirstFailure = false;
    private bool $configuredFromAttributes = false;
    // The validator getValidatorInstance() last built, which safe() and
    // validationRules() read.
    private ?Validator $currentValidator = null;
    private static bool $globalFailOnUnknownFields = false;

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
        return $this->nearestClassWithAttribute(vec[$attribute])
            ?->getAttributeClass($attribute);
    }

    // This request's class or its nearest parent declaring one of the
    // given attributes. Laravel also stops at a class declaring one of the
    // given properties; Hack properties carry no declaring-class lookup
    // here, so attributes win over properties.
    protected function nearestClassWithAttribute(
        vec<class<\HH\ClassAttribute>> $attributes,
    ): ?\ReflectionClass {
        $reflection = new \ReflectionClass(static::class);
        while (true) {
            foreach ($attributes as $attribute)
                if ($reflection->getAttributeClass($attribute) is nonnull)
                    return $reflection;
            $parent = $reflection->getParentClass();
            if (!($parent is \ReflectionClass)) return null;
            $reflection = $parent;
        }
    }

    // Make every form request reject input fields no rule names, unless
    // its FailOnUnknownFields attribute says otherwise.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public static function failOnUnknownFields(bool $value = true): void {
        self::$globalFailOnUnknownFields = $value;
    }

    public static function flushState(): void {
        self::$globalFailOnUnknownFields = false;
    }

    protected function shouldFailOnUnknownFields(): bool {
        $attribute =
            $this->nearestAttribute(Attributes\FailOnUnknownFields::class);
        return $attribute?->value ?? self::$globalFailOnUnknownFields;
    }

    // The rule paths validate() gave the validator, standing for the keys
    // of Laravel's rules(); the rules themselves are the validator's.
    protected function validationRules(): keyset<string> {
        return $this->currentValidator?->rulePatterns() ?? keyset[];
    }

    // Adds a prohibited error for each request body field (the query
    // string on GET requests is not checked) that no rule names.
    protected function validateNoUnknownFields(Validator $validator): void {
        $allowedKeys = vec($this->validationRules());
        $request = $this->request();
        $input = $request->isJson() ? $request->json() : $request->post();
        $input = Dict\filter_keys(
            $input is dict<_, _> ? dict($input) : dict[],
            $key ==> $key !== '_token' && $key !== '_method',
        );
        foreach ($this->dotInputKeys($input) as $inputKey) {
            if (!$this->isKnownField($inputKey, $allowedKeys)) {
                $inputKey = Str\replace($inputKey, '\\.', '.');
                $message = (string)$validator->getTranslator()
                    ->get('validation.prohibited', dict[
                        'attribute' => Str\replace($inputKey, '_', ' '),
                    ]);
                $validator->errors()->add($inputKey, $message);
            }
        }
    }

    // The input's keys in dot notation, with literal dots escaped.
    protected function dotInputKeys(
        dict<arraykey, mixed> $input,
        string $prefix = '',
    ): vec<string> {
        $keys = vec[];
        foreach ($input as $key => $value) {
            $key = $prefix.Str\replace((string)$key, '.', '\\.');
            if ($value is KeyedContainer<_, _> && !C\is_empty($value)) {
                $keys = Vec\concat(
                    $keys,
                    $this->dotInputKeys(dict($value), $key.'.'),
                );
            } else {
                $keys[] = $key;
            }
        }
        return $keys;
    }

    protected function isKnownField(
        string $inputKey,
        vec<string> $allowedKeys,
    ): bool {
        foreach ($allowedKeys as $ruleKey) {
            if ($ruleKey === $inputKey) return true;
            if (
                Str\ends_with($inputKey, '_confirmation') &&
                $ruleKey === Str\slice($inputKey, 0, Str\length($inputKey) - 13)
            ) return true;
            if (Str\contains($ruleKey, '*')) {
                $pattern = '/^'.
                    Str\replace(
                        (string)\preg_quote($ruleKey, '/'),
                        '\\*',
                        '(?:[^.\\\\]|\\\\.)+',
                    ).
                    '$/';
                if (\preg_match($pattern, $inputKey) === 1) return true;
            }
        }
        return false;
    }

    // The validated input, or only the given keys of it.
    public function safe(
        ?vec<string> $keys = null,
    ): \Illuminate\Support\ValidatedInput {
        $validator = $this->currentValidator;
        if ($validator is null)
            throw new \LogicException('The form request has not validated.');
        $safe = $validator->safe();
        return $keys is null
            ? $safe
            : new \Illuminate\Support\ValidatedInput($safe->only($keys));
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
    private function setRequest(Request $request): this {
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
        \Illuminate\Contracts\Container\Container $container,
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
        if ($validator is nonnull) {
            $this->currentValidator = $validator;
            return $validator;
        }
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
        if ($this->shouldFailOnUnknownFields())
            $validator = $validator->after(
                (Validator $validator) ==>
                    $this->validateNoUnknownFields($validator),
            );
        $this->currentValidator = $validator;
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
