namespace Illuminate\Validation;

use type Illuminate\Http\Request;

trait ValidatesWhenResolvedTrait<+T> {
    abstract protected function passesAuthorization(
        Request $request,
    ): Awaitable<bool>;
    abstract protected function failedAuthorization(Request $request): noreturn;
    abstract protected function getValidatedData(
        Request $request,
    ): Awaitable<T>;

    public async function validateResolved(Request $request): Awaitable<T> {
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

    protected function prepareForValidation(Request $_request): void {}

    protected function passedValidation(Request $_request): void {}

    protected function failedValidation(
        Request $_request,
        ValidationException $error,
    ): noreturn {
        throw $error;
    }
}
