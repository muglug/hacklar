# Requests, responses and validation

## Reading input

Use `Request::all()` to combine form or JSON input with uploaded files. Files fill blank fields and preserve nonempty values. Pass a list of dotted paths to select fields, or use `allFiles()` for the typed upload tree.

Use `input($path, $default)` to read a single form, JSON, or query value. It follows dotted paths and supports `*`, `{first}`, `{last}`, and escaped markers. `has()` and `exists()` check exact top-level keys before following dots, including literal dotted keys and keys whose values are null. `only()` and `except()` select from the combined input and files. `filled()` checks the input bag and treats missing values, nulls, and whitespace-only strings as empty.

Requests, `Fluent`, `ValidatedInput` and command input expose `boolean()`, `integer()`, `float()` and `clamp()` for dotted input paths. The scalar accessors accept typed defaults. Pass `true` as the third argument for strict validation. `clamp()` applies its bounds to the numeric input or fallback. `array()` and `collect()` return native Hack dicts for the input, a dotted path, or a vector of field paths.

Pass a Hack enum class pointer, such as `Priority::class`, to `enum()` or `enums()`. `enums()` retains the original keys when it skips invalid values. `str()` and `string()` return native Hack strings. Supply a value or a lazy callback as a default for `enum()`, `str()`, or `string()`.

Use `date()` to read a `DateTimeImmutable` with an optional parsing format and timezone. Blank or absent values return null. Invalid input raises `InvalidArgumentException`.

Use `Request::merge()` to normalize input with dotted paths, `mergeIfMissing()` to fill absent values, and `replace()` to replace the active input source. JSON normalization updates the decoded input while preserving the raw request body.

Use `Request::header()` for case-insensitive header names, `cookie()` for case-sensitive cookie names, and `bearerToken()` to read a bearer token. `hasHeader()` and `hasCookie()` also recognize values that are empty strings.

Use `Request::prefers()` to choose from offered MIME types. `accepts()`, `wantsJson()`, and `expectsJson()` expose the request's content preferences, including vendor JSON and AJAX requests.

## Responses

Server responses support fluent `header()`, `withHeaders()`, and `withoutHeader()` methods. Use `header($name, $value, false)` to append a repeated header. The public `headers` dictionary exposes the primary value. Typed replacement and removal also clear appended values. `withCookie()` accepts the same serialized cookie as `cookie()`.

Use `Request::prefers` to choose between offered media types using the Accept header. `Response::stream` accepts a chunk producer. `Response::file` streams files and supports a download filename. The Vite asset handler uses it to serve compiled browser bundles.

API resources are Laravel's `Illuminate\Http\Resources`. Extend `JsonResource`, set `const type TResource` to the wrapped type, and read the typed `$this->resource` in `toArray()`. There is no `__get` delegation. `make()` checks its argument against `TResource`. `collection()` and `ResourceCollection` wrap collections and paginators. Paginated responses add Laravel's `links` and `meta`. `toResponse()` and `response()` build a `JsonResponse`, which returns 201 for a model that was just created. The conditional helpers work as in Laravel: `when`, `mergeWhen`, `whenLoaded`, `whenCounted`, `whenAggregated` and `whenPivotLoaded`. They take values instead of closures. When a default is left out, the key is dropped. To change the wrapper for a single class, override `wrapper()` or `forcesWrapping()`; `wrap()` and `withoutWrapping()` change the default for every resource. `example/UserResource.hack` serves `/users/{id}`. JSON:API resources are not ported.

## Validation and form requests

Form requests support JSON and URL-encoded or multipart form fields through `Request::input()`. `Validator::field()` accepts reusable rules and dotted paths, including list elements such as `items.*.name`. Call `validated()` to retrieve the values selected by those rules or `safe()` for a `ValidatedInput` with `only()`, `except()`, and typed input accessors. Both throw the accumulated validation errors. Form requests run `prepareForValidation()`, async `authorize()`, and validation before the route action. Override `getValidatedData()` for asynchronous checks such as database existence or uniqueness. Keep database constraints on values that must remain unique under concurrent writes.

`Validation::field` accepts dot paths, numeric list positions and wildcards over lists or dictionaries. Built-in rules include required and nullable values, choices, numeric ranges, list length and uniqueness, patterns, calendar dates, and accepted checkboxes. Use `sometimes` for conditional validation and `same` to compare top-level fields.

Add `Validator::bail()` to skip the remaining rules for a field after its first error. Set `stopOnFirstFailure()` before adding field checks to skip subsequent fields after an error. Form requests can override `validationData(Request $request)` and configure the request-local validator in `withValidator(Request $request, Validator $validator)`. Use `getValidatorInstance($request)` to build that validator in typed validation methods.

Use `Validator::after()` to register synchronous callbacks that can inspect `getData()` and `errors()`, and add messages with `add()`. Form requests can return these callbacks from `after(Request $request, Validator $validator)`. Explicit `passes()` and `fails()` rerun the callbacks using the eager rule results. `check()`, `errors()`, and the validated output accessors reuse the latest result.

Gate callbacks and FormRequest authorization can return an `Illuminate\Auth\Access\Response`. Use `deny($message, $code)` to attach a reason or `denyAsNotFound()` to return a 404. A denied form request skips validation and the route action.

Set a form request's `$redirect` and `$errorBag` for browser error feedback. The handler redirects and flashes the named errors through the active session middleware. JSON validation failures default to HTTP 422. `ValidationException::withMessages()` builds a failure from field messages and accepts a custom status.

Use `Request::old()` on the next request to refill a form after a validation redirect. The exception handler excludes password fields and uploads from old input. Use `dontFlash()` to exclude additional field paths. Application code can also explicitly store raw input with `flash()`, `flashOnly()`, or `flashExcept()`, and clear it with `flush()`.

## Precognition

Attach the `Illuminate\Foundation\Http\Middleware\HandlePrecognitiveRequests` handler to opt a route into validation previews. With `Precognition: true`, a preview runs the form's preparation, authorization, and validators and stops before the route action. An optional `Precognition-Validate-Only` header selects comma-separated fields such as `name,items.*.email`. A successful selection returns 204 with `Precognition-Success: true` before the form projects its typed result. Validation rules built through `getValidatorInstance()` use the selection, and configured post-validation callbacks run before success is signaled.

## Browser form feedback

The form at `/app` sends people to `POST /users`. Browsers and Inertia visits receive a 303 back to the directory. Invalid input returns field errors and the submitted ID, name, and email. API clients still receive a 422 JSON response. `BrowserForm` accepts an application-local return path and an explicit set of fields to restore. It stores feedback for five minutes behind a secure, HTTP-only cookie. The destination consumes it once, including across an Inertia version reload. Server-rendered handlers can call `pull` directly. `auth:prune` also removes expired form feedback.

## Testing HTTP handlers

`Illuminate\Foundation\Testing\TestCase` sends requests through the HTTP kernel with Laravel's `get`, `postJson` and related methods and returns a `TestResponse`. The feature scripts use `tests/support/FeatureTest.hack`, a test case that builds a fresh application against a migrated, private in-memory SQLite database. It keeps response cookies, logs in with `loginAs`, and asserts persisted rows with `assertDatabaseHas`. The example in `tests/client.hack` exercises authenticated requests, database writes, and logout. Call its `close()` in a finally block.

[Back to the documentation index](README.md)
