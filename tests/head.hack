namespace Hacklar\Test;

use namespace Hacklar;
use namespace HH\Lib\Str;
use type Facebook\XHP\HTML\a;

<<__EntryPoint>>
async function head_test(): Awaitable<void> {
    $text = '<Ada & co>';
    $href = '/people?a=1&b=2';
    $response = await Hacklar\View::render(<a href={$href}>{$text}</a>);
    invariant(
        $response->body ===
            '<a href="/people?a=1&amp;b=2">&lt;Ada &amp; co&gt;</a>' &&
            ($response->headers['Content-Type'] ?? '') ===
                'text/html; charset=utf-8' &&
            ($response->headers['Content-Security-Policy'] ?? '') !== '',
        'XHP escapes attributes and content and uses regular view headers',
    );
    $defaults =
        (new \Laravel\Head\Head('Website'))->meta('description', 'Default');
    $page = $defaults->titled('A < B')
        ->meta('description', '"one"')
        ->meta('og:title', 'A < B', true)
        ->meta('twitter:card', 'summary')
        ->link('canonical', 'https://example.test/?a=1&b=2')
        ->structured('article', dict['text' => '</script><img>']);
    $html = await $page->element()->toStringAsync();
    invariant(
        Str\contains($html, 'A &lt; B') &&
            Str\contains($html, '&quot;one&quot;') &&
            Str\contains($html, 'a=1&amp;b=2') &&
            !Str\contains($html, '</script><img>'),
        'Metadata escaping',
    );
    $defaultHtml = await $defaults->element()->toStringAsync();
    invariant(
        !Str\contains($html, 'Default') &&
            Str\contains($defaultHtml, 'Default'),
        'Independent page overrides',
    );
    $document = await Hacklar\View::page($page, <a href={$href}>{$text}</a>);
    invariant(
        Str\starts_with($document->body, '<!DOCTYPE html><html lang="en">') &&
            Str\contains($document->body, '<title>A &lt; B</title>') &&
            Str\contains($document->body, '<body>'.$response->body.'</body>'),
        'The XHP document composes a doctype, metadata and content',
    );
    $withAssets = $page->withAssets(
        new \Illuminate\Foundation\Vite(__DIR__, true),
        vec['resources/css/site.css', 'resources/js/site.ts'],
        'opaque-nonce',
    );
    $wired = await $withAssets->element()->toStringAsync();
    invariant(
        Str\contains($wired, 'href="/resources/css/site.css"') &&
            Str\contains($wired, 'src="/resources/js/site.ts"') &&
            Str\contains($wired, 'nonce="opaque-nonce"') &&
            !Str\contains($html, '/resources/'),
        'Standalone XHP heads share Vite tags and can supply a nonce',
    );
}
