namespace Hacklar\Test\Laravel\Support;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Contracts\Support\{Arrayable, Htmlable, Jsonable};
use type Illuminate\Support\{Collection, Js};

/**
 * Port of laravel/framework tests/Support/SupportJsTest.php. testObjects
 * is left out: Hack has no (object) casts to stdClass. Anonymous classes
 * are named JsTest* classes, (string) casts are __toString(), lists are
 * vecs and associative arrays dicts, and collect() is a Collection.
 * testBackedEnums uses Hack enums, which are their values.
 */
final class SupportJsTest extends TestCase {
    public function testScalars(): void {
        self::assertSame('false', Js::from(false)->__toString());
        self::assertSame('true', Js::from(true)->__toString());
        self::assertSame('1', Js::from(1)->__toString());
        self::assertSame('1.1', Js::from(1.1)->__toString());
        self::assertSame('[]', Js::from(vec[])->__toString());
        self::assertSame('[]', Js::from(new Collection())->__toString());
        self::assertSame('null', Js::from(null)->__toString());
        self::assertSame(
            "'Hello world'",
            Js::from('Hello world')->__toString(),
        );
        self::assertSame(
            "'Hèlló world'",
            Js::from('Hèlló world')->__toString(),
        );
        self::assertSame(
            "'\\u003Cdiv class=\\u0022foo\\u0022\\u003E\\u0027quoted html\\u0027\\u003C\\/div\\u003E'",
            Js::from('<div class="foo">\'quoted html\'</div>')->__toString(),
        );
    }

    public function testArrays(): void {
        self::assertSame(
            "JSON.parse('[\\u0022hello\\u0022,\\u0022world\\u0022]')",
            Js::from(vec['hello', 'world'])->__toString(),
        );

        self::assertSame(
            "JSON.parse('{\\u0022foo\\u0022:\\u0022hello\\u0022,\\u0022bar\\u0022:\\u0022world\\u0022}')",
            Js::from(dict['foo' => 'hello', 'bar' => 'world'])->__toString(),
        );
    }

    public function testJsonSerializable(): void {
        // JsonSerializable should take precedence over Arrayable, so we'll
        // implement both and make sure the correct data is used.
        $data = new JsTestJsonSerializableArrayable();

        self::assertSame(
            "JSON.parse('{\\u0022foo\\u0022:\\u0022hello\\u0022,\\u0022bar\\u0022:\\u0022world\\u0022}')",
            Js::from($data)->__toString(),
        );
    }

    public function testJsonable(): void {
        // Jsonable should take precedence over JsonSerializable and Arrayable, so we'll
        // implement all three and make sure the correct data is used.
        $data = new JsTestJsonableJsonSerializableArrayable();

        self::assertSame(
            "JSON.parse('{\\u0022foo\\u0022:\\u0022hello\\u0022,\\u0022bar\\u0022:\\u0022world\\u0022}')",
            Js::from($data)->__toString(),
        );
    }

    public function testArrayable(): void {
        $data = new JsTestArrayable();

        self::assertSame(
            "JSON.parse('{\\u0022foo\\u0022:\\u0022hello\\u0022,\\u0022bar\\u0022:\\u0022world\\u0022}')",
            Js::from($data)->__toString(),
        );
    }

    public function testHtmlable(): void {
        $data = new JsTestHtmlable();

        self::assertSame(
            "'\u{5c}u003Cp\u{5c}u003EHello, World!\u{5c}u003C\u{5c}/p\u{5c}u003E'",
            Js::from($data)->__toString(),
        );

        $data = new JsTestHtmlableArrayable();

        self::assertSame(
            "JSON.parse('{\\u0022foo\\u0022:\\u0022hello\\u0022,\\u0022bar\\u0022:\\u0022world\\u0022}')",
            Js::from($data)->__toString(),
        );

        $data = new JsTestHtmlableJsonable();

        self::assertSame(
            "JSON.parse('{\\u0022foo\\u0022:\\u0022hello\\u0022,\\u0022bar\\u0022:\\u0022world\\u0022}')",
            Js::from($data)->__toString(),
        );

        $data = new JsTestHtmlableJsonSerializable();

        self::assertSame(
            "JSON.parse('{\\u0022foo\\u0022:\\u0022hello\\u0022,\\u0022bar\\u0022:\\u0022world\\u0022}')",
            Js::from($data)->__toString(),
        );
    }

    public function testBackedEnums(): void {
        self::assertSame('2', Js::from(JsTestIntBackedEnum::TWO)->__toString());
        self::assertSame(
            "'Hello world'",
            Js::from(JsTestStringBackedEnum::HELLO_WORLD)->__toString(),
        );
    }
}

enum JsTestIntBackedEnum: int {
    ONE = 1;
    TWO = 2;
}

enum JsTestStringBackedEnum: string {
    HELLO_WORLD = 'Hello world';
}

final class JsTestJsonSerializableArrayable
    implements \JsonSerializable, Arrayable<string, string> {
    /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] What json_encode would read without the interfaces. */
    public string $foo = 'not hello';

    /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] What json_encode would read without the interfaces. */
    public string $bar = 'not world';

    public function jsonSerialize(): dict<string, string> {
        return dict['foo' => 'hello', 'bar' => 'world'];
    }

    public function toArray(): dict<string, string> {
        return dict['foo' => 'not hello', 'bar' => 'not world'];
    }
}

final class JsTestJsonableJsonSerializableArrayable
    implements Jsonable, \JsonSerializable, Arrayable<string, string> {
    /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] What json_encode would read without the interfaces. */
    public string $foo = 'not hello';

    /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] What json_encode would read without the interfaces. */
    public string $bar = 'not world';

    public function toJson(int $options = 0): string {
        return \json_encode(dict['foo' => 'hello', 'bar' => 'world'], $options)
            as string;
    }

    public function jsonSerialize(): dict<string, string> {
        return dict['foo' => 'not hello', 'bar' => 'not world'];
    }

    public function toArray(): dict<string, string> {
        return dict['foo' => 'not hello', 'bar' => 'not world'];
    }
}

final class JsTestArrayable implements Arrayable<string, string> {
    /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] What json_encode would read without the interfaces. */
    public string $foo = 'not hello';

    /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] What json_encode would read without the interfaces. */
    public string $bar = 'not world';

    public function toArray(): dict<string, string> {
        return dict['foo' => 'hello', 'bar' => 'world'];
    }
}

final class JsTestHtmlable implements Htmlable {
    public function toHtml(): string {
        return '<p>Hello, World!</p>';
    }
}

final class JsTestHtmlableArrayable
    implements Htmlable, Arrayable<string, string> {
    public function toHtml(): string {
        return '<p>Hello, World!</p>';
    }

    public function toArray(): dict<string, string> {
        return dict['foo' => 'hello', 'bar' => 'world'];
    }
}

final class JsTestHtmlableJsonable implements Htmlable, Jsonable {
    public function toHtml(): string {
        return '<p>Hello, World!</p>';
    }

    public function toJson(int $options = 0): string {
        return \json_encode(dict['foo' => 'hello', 'bar' => 'world'], $options)
            as string;
    }
}

final class JsTestHtmlableJsonSerializable
    implements Htmlable, \JsonSerializable {
    public function toHtml(): string {
        return '<p>Hello, World!</p>';
    }

    public function jsonSerialize(): dict<string, string> {
        return dict['foo' => 'hello', 'bar' => 'world'];
    }
}

<<__EntryPoint>>
async function laravel_support_js_test(): Awaitable<void> {
    await (new SupportJsTest())->run();
}
