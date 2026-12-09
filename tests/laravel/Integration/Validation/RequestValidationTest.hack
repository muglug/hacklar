namespace Hacklar\Test\Laravel\Integration\Validation;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Http\{Request, UploadedFile};
use type Illuminate\Validation\ValidationException;

/**
 * Port of laravel/framework tests/Integration/Validation/RequestValidationTest.php.
 *
 * validate() and validateWithBag() are Request methods rather than
 * macros. Symfony's UploadedFile is the Illuminate UploadedFile, created
 * in test mode from this file. Nothing is left out.
 */
final class RequestValidationTest extends TestCase {
    public function testValidateMacro(): void {
        $request = Request::create('/', 'GET', dict['name' => 'Taylor']);

        $validated = $request->validate(dict['name' => 'string']);

        self::assertSame(dict['name' => 'Taylor'], $validated);
    }

    public function testValidateMacroWhenItFails(): void {
        $request = Request::create('/', 'GET', dict['name' => null]);

        self::assertThrows(
            ValidationException::class,
            () ==> $request->validate(dict['name' => 'string']),
        );
    }

    public function testValidateWithBagMacro(): void {
        $request = Request::create('/', 'GET', dict['name' => 'Taylor']);

        $validated =
            $request->validateWithBag('some_bag', dict['name' => 'string']);

        self::assertSame(dict['name' => 'Taylor'], $validated);
    }

    public function testValidateWithBagMacroWhenItFails(): void {
        $request = Request::create('/', 'GET', dict['name' => null]);

        try {
            $request->validateWithBag('some_bag', dict['name' => 'string']);
            self::fail();
        } catch (ValidationException $validationException) {
            self::assertSame('some_bag', $validationException->errorBag);
        }
    }

    public function testValidateFileWithEmptyTextFieldDoesNotBypassValidation(
    ): void {
        // This is the security fix for SECO-675: an empty text field should
        // not shadow an uploaded file, allowing it to bypass validation
        // rules like 'nullable', 'image', 'mimes', 'max', etc.
        $file = self::file('avatar.jpg');
        $request = Request::create(
            '/',
            'POST',
            dict['avatar' => ''],
            dict[],
            dict['avatar' => $file],
        );

        // The validation data should contain the file, not the empty
        // string, so the 'image' rule will properly validate it
        $validationData = $request->all();
        self::assertInstanceOf(UploadedFile::class, (
            $validationData['avatar'] ?? null
        ));

        // This should fail because the file is not a valid image
        self::assertThrows(
            ValidationException::class,
            () ==> $request->validate(dict['avatar' => 'required|image']),
        );
    }

    public function testValidateNullableFileWithEmptyTextFieldAllowsFile(
    ): void {
        $file = self::file('document.pdf');
        $request = Request::create(
            '/',
            'POST',
            dict['document' => ''],
            dict[],
            dict['document' => $file],
        );

        // With an empty text field, the file should not be shadowed
        $validationData = $request->all();
        self::assertInstanceOf(
            UploadedFile::class,
            ($validationData['document'] ?? null),
        );

        // Validation should check the actual file, not the empty string
        try {
            $request->validate(dict['document' => 'nullable|image']);
            self::fail(
                'Expected ValidationException for file that is not an image',
            );
        } catch (ValidationException $e) {
            // The document file should fail the 'image' rule
            self::assertArrayHasKey('document', $e->errors());
        }
    }

    public function testValidateNullableFileWithNoInputAllowsFile(): void {
        $file = self::file('avatar.jpg');
        $request = Request::create(
            '/',
            'POST',
            dict[],
            dict[],
            dict['avatar' => $file],
        );

        $validationData = $request->all();
        self::assertInstanceOf(UploadedFile::class, (
            $validationData['avatar'] ?? null
        ));
    }

    public function testValidatePreservesNonEmptyInputOverFile(): void {
        $file = self::file('avatar.jpg');
        $request = Request::create(
            '/',
            'POST',
            dict['field' => 'text-value'],
            dict[],
            dict['field' => $file],
        );

        $validationData = $request->all();

        // Non-empty text input should still win over files
        self::assertSame('text-value', ($validationData['field'] ?? null));

        // But the file should still be accessible via file()
        self::assertInstanceOf(UploadedFile::class, $request->file('field'));
    }

    private static function file(string $name): UploadedFile {
        return new UploadedFile(__FILE__, $name, null, null, true);
    }
}

<<__EntryPoint>>
async function laravel_integration_validation_request_validation_test(
): Awaitable<void> {
    await (new RequestValidationTest())->run();
}
