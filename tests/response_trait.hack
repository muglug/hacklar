namespace Hacklar\Test;

use namespace HH\Lib\File;
use type Illuminate\Cookie\Middleware\EncryptCookies;
use type Illuminate\Encryption\Encrypter;
use type Illuminate\Foundation\Exceptions\Handler;
use type Illuminate\Http\Exceptions\HttpResponseException;
use type Illuminate\Http\{Request, Response};
use type Hacklar\Cipher;

async function response_trait_accessors(Request $request): Awaitable<void> {
    $payload = dict['notice' => 'complete'];
    $response = Response::json($payload, 422);
    invariant(
        $response->status() === 422 &&
            $response->statusText() === 'Unprocessable Content' &&
            $response->content() === '{"notice":"complete"}' &&
            $response->getOriginalContent() === $payload,
        'JSON preserves the original payload and the encoded body',
    );

    $response->status = 599;
    $response->body = 'updated';
    invariant(
        $response->status() === 599 &&
            $response->statusText() === 'unknown status' &&
            $response->content() === 'updated' &&
            $response->getOriginalContent() === $payload,
        'Accessors reflect the public bags and retain original content',
    );

    $exception = new \RuntimeException('fixture');
    try {
        $response->withException($exception)->throwResponse();
    } catch (HttpResponseException $error) {
        $handled = await (new Handler())->handleAsync($request, $error);
        invariant(
            $handled === $response && $handled->exception === $exception,
            'The exception handler returns the same response and its exception',
        );
    }

    $source = File\open_read_only(__FILE__);
    $handleResponse = Response::fromHandle($source, dict[]);
    $content = $handleResponse->content();
    $original = $handleResponse->getOriginalContent();
    $nextBytes = await $source->readAllowPartialSuccessAsync(9);
    invariant(
        $content === '' && $original === '' && $nextBytes === 'namespace',
        'Reading response metadata leaves the file source untouched',
    );
    $handleResponse->withoutBody();

    $cookies = (new Response(200, ''))
        ->withCookies(vec['prior=one', 'prior=two'])
        ->header('set-cookie', 'replacement=one')
        ->withCookie('replacement=two');
    invariant(
        $cookies->headers === dict['Set-Cookie' => 'replacement=one'] &&
            $cookies->additionalCookies === vec['replacement=two'] &&
            $cookies->withoutHeader(vec['SET-COOKIE'])->headers === dict[] &&
            $cookies->additionalCookies === vec[],
        'Replacing and removing Set-Cookie updates both public cookie bags',
    );
}

<<__EntryPoint>>
async function test_response_trait(): Awaitable<void> {
    $request = Request::capture();
    await response_trait_accessors($request);

    $middleware = new EncryptCookies(
        new Encrypter('0123456789abcdef0123456789abcdef', Cipher::AES256CBC),
    );
    $middleware->disableFor('clear');
    $reply = await $middleware->handle($request, async $_ ==> {
        $started = new \HH\Lib\Ref(false);
        $response = Response::stream('text/plain', () ==> {
            $started->value = true;
            return vec['first ', 'second'];
        });
        invariant(
            $response->content() === '' &&
                $response->getOriginalContent() === '' &&
                !$started->value,
            'Accessors leave the stream producer untouched',
        );
        $response->status = 202;
        $response->header('X-Sequence', vec['one', 'two'])
            ->header('x-sequence', 'three', false)
            ->header('X-Replaced', vec['discarded', 'discarded'])
            ->withHeaders(dict['x-replaced' => 'current'])
            ->header('X-Direct-Removal', vec['discarded', 'discarded'])
            ->header('X-Typed-Removal', vec['discarded', 'discarded'])
            ->withoutHeader('x-typed-removal');
        $response->headers['X-Sequence'] = 'direct';
        unset($response->headers['X-Direct-Removal']);

        $response->headers['set-cookie'] = 'secret=encrypted; Path=/';
        return $response->header('Set-Cookie', 'clear=visible; Path=/', false)
            ->withoutCookies(vec['expired'], shape('path' => '/fixture'));
    });
    await $reply->sendAsync();
}
