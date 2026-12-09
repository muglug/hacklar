namespace Hacklar\Test\Laravel\Integration\Translation;

use namespace HH\Lib\{C, Str};
use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\DataProvider;
use type HH\Lib\Ref;
use type Illuminate\Filesystem\Filesystem;
use type Illuminate\Http\Testing\FileFactory;
use type Illuminate\Translation\{FileLoader, Translator};
use type Illuminate\Validation\Factory as ValidationFactory;
use type Illuminate\Validation\Rules\File;

/**
 * Port of laravel/framework tests/Integration/Translation/TranslatorTest.php.
 *
 * The application's translator is a Translator over a FileLoader with the
 * fallback locale 'en', and $this->app->setLocale() is setLocale(). Group
 * files are JSON here, so Fixtures/lang/{en,fr}/app.php are app.json.
 * $_SERVER['__missing_translation_key'] is a Ref the callback writes;
 * missing-key callbacks return ?string. $this->app['validator'] is a
 * validation Factory over the translator, and UploadedFile::fake() is a
 * FileFactory. Nothing is left out.
 */
final class TranslatorTest extends TestCase {
    private Translator $translator;

    public function __construct() {
        $this->translator = self::translator();
    }

    <<__Override>>
    protected function setUp(): void {
        $this->translator = self::translator();
    }

    private static function translator(): Translator {
        $translator =
            new Translator(new FileLoader(new Filesystem(), vec[]), 'en');
        $translator->setFallback('en');
        $translator->addNamespace('tests', __DIR__.'/Fixtures/lang');
        $translator->addJsonPath(__DIR__.'/Fixtures/lang');
        return $translator;
    }

    public function testItCanGetFromLocaleForJson(): void {
        self::assertSame('30 Days', $this->translator->get('30 Days'));

        $this->translator->setLocale('fr');

        self::assertSame('30 jours', $this->translator->get('30 Days'));
    }

    public function testItCanCheckLanguageExistsHasFromLocaleForJson(): void {
        self::assertTrue($this->translator->has('1 Day'));
        self::assertTrue($this->translator->hasForLocale('1 Day'));
        self::assertTrue($this->translator->hasForLocale('30 Days'));

        $this->translator->setLocale('fr');

        self::assertFalse($this->translator->has('1 Day'));
        self::assertFalse($this->translator->hasForLocale('1 Day'));
        self::assertTrue($this->translator->hasForLocale('30 Days'));
    }

    public function testItCanCheckKeyExistsWithoutTriggeringHandleMissingKeys(
    ): void {
        $missing = new Ref<?string>(null);
        $this->translator->handleMissingKeysUsing(($key, $_, $_, $_) ==> {
            $missing->value = $key;
            return null;
        });

        self::assertFalse($this->translator->has('Foo Bar'));
        self::assertNull($missing->value);

        self::assertFalse($this->translator->hasForLocale('Foo Bar', 'nl'));
        self::assertNull($missing->value);
    }

    public function testItCanHandleMissingKeysUsingCallback(): void {
        $missing = new Ref<?string>(null);
        $this->translator->handleMissingKeysUsing(($key, $_, $_, $_) ==> {
            $missing->value = $key;
            return 'callback key';
        });

        $key = $this->translator->get('some missing key');

        self::assertSame('callback key', $key);
        self::assertSame('some missing key', $missing->value);

        $this->translator->handleMissingKeysUsing(null);
    }

    public function testItCanHandleMissingKeysNoReturn(): void {
        $missing = new Ref<?string>(null);
        $this->translator->handleMissingKeysUsing(($key, $_, $_, $_) ==> {
            $missing->value = $key;
            return null;
        });

        $key = $this->translator->get('some missing key');

        self::assertSame('some missing key', $key);
        self::assertSame('some missing key', $missing->value);

        $this->translator->handleMissingKeysUsing(null);
    }

    public function testItReturnsCorrectLocaleForMissingKeys(): void {
        $missingLocale = new Ref<?string>(null);
        $this->translator->handleMissingKeysUsing(($_, $_, $locale, $_) ==> {
            $missingLocale->value = $locale;
            return null;
        });

        $this->translator->get('some missing key', dict[], 'ht');

        self::assertSame('ht', $missingLocale->value);

        $this->translator->handleMissingKeysUsing(null);
    }

    public function testFileValidationDoesNotAttemptToTranslateAlreadyTranslatedMessages(
    ): void {
        $keysLookedUp = new Ref(vec<string>[]);

        $this->translator->handleMissingKeysUsing(($key, $_, $_, $_) ==> {
            $keysLookedUp->value[] = $key;
            return null;
        });

        $validator = (new ValidationFactory($this->translator))->make(
            dict['file' => (new FileFactory())->create('file.pdf')],
            dict['file' => vec[File::types(vec['txt'])]],
        );

        $validator->fails();

        self::assertFalse(C\contains(
            $keysLookedUp->value,
            'The file field must be a file of type: txt.',
        ));

        $this->translator->handleMissingKeysUsing(null);
    }

    <<DataProvider('greetingChoiceDataProvider')>>
    public function testItCanHandleChoice(
        int $count,
        string $expected,
        ?string $locale = null,
    ): void {
        if ($locale is nonnull) {
            $this->translator->setLocale($locale);
        }

        $name = 'Taylor';

        self::assertSame(
            self::fill($expected, $name, $count),
            $this->translator
                ->choice('tests::app.greeting', $count, dict['name' => $name]),
        );
    }

    <<DataProvider('greetingChoiceDataProvider')>>
    public function testItCanHandleChoiceWithChoiceSeparatorInReplaceString(
        int $count,
        string $expected,
        ?string $locale = null,
    ): void {
        if ($locale is nonnull) {
            $this->translator->setLocale($locale);
        }

        $name = 'Taylor | Laravel';

        self::assertSame(
            self::fill($expected, $name, $count),
            $this->translator
                ->choice('tests::app.greeting', $count, dict['name' => $name]),
        );
    }

    public function greetingChoiceDataProvider(): vec<(int, string, ?string)> {
        return vec[
            tuple(0, 'Hello :name', null),
            tuple(3, 'Hello :name, you have 3 unread messages', null),
            tuple(0, 'Bonjour :name', 'fr'),
            tuple(3, 'Bonjour :name, vous avez :count messages non lus', 'fr'),
        ];
    }

    // strtr($expected, [':name' => $name, ':count' => $count]).
    private static function fill(
        string $expected,
        string $name,
        int $count,
    ): string {
        return Str\replace_every(
            $expected,
            dict[':name' => $name, ':count' => (string)$count],
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_translation_translator_test(
): Awaitable<void> {
    await (new TranslatorTest())->run();
}
