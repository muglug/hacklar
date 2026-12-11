namespace Hacklar\Test;

use namespace HH\Lib\Str;
use type Facebook\XHP\HTML\{body, head, html, p, strong};
use type HackCompat\View\ViewRegistry;
use type Illuminate\Contracts\View\Factory as FactoryContract;
use type Illuminate\Foundation\Application;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Mail\Mailable;
use type Illuminate\Session\{ArraySessionHandler, Store};
use type Illuminate\Support\{MessageBag, ViewErrorBag};
use type Illuminate\View\{Factory, ViewServiceProvider};
use type Illuminate\View\Middleware\ShareErrorsFromSession;

/**
 * The view factory as the application wires it: ViewServiceProvider binds
 * the factory over the ViewRegistry, whose callback and XHP views render
 * through the callback and xhp engines, with static files from the view
 * path through the file engine.
 */
<<__EntryPoint>>
async function views_test(): Awaitable<void> {
    $app = Application::configure()
        ->withProviders(vec[
            ViewServiceProvider::class,
            \Illuminate\Routing\RoutingServiceProvider::class,
        ])
        ->create();
    $app->boot();
    \Illuminate\Support\Facades\Facade::setFacadeApplication($app);

    $views = $app->get<ViewRegistry>();
    $factory = $app->get<Factory>();
    invariant(
        $app->get<FactoryContract>() === $factory,
        'The contract resolves the shared factory',
    );
    invariant(
        $factory->shared('app') === $app,
        'The provider shares the application',
    );

    $views->callback(
        'emails.welcome',
        async $data ==> 'Welcome, '.(($data['name'] ?? null) as string).'!',
    );
    $views->xhp(
        'pages.greeting',
        $data ==>
            <p>Hello <strong>{($data['name'] ?? null) as string}</strong></p>,
    );
    $views->xhp(
        'pages.document',
        $data ==>
            <html>
                <head />
                <body>{($data['title'] ?? null) as string}</body>
            </html>,
    );

    invariant(
        $factory->exists('emails/welcome') && !$factory->exists('missing'),
        'Registered views exist under normalized names',
    );
    invariant(
        await $factory->make('emails/welcome', dict['name' => 'Ada'])
            ->render() ===
            'Welcome, Ada!',
        'Callback views render from their data',
    );
    invariant(
        await $factory->make('pages.greeting', dict['name' => '<Ada>'])
            ->render() ===
            '<p>Hello <strong>&lt;Ada&gt;</strong></p>',
        'XHP views escape their data',
    );
    invariant(
        Str\starts_with(
            await $factory->make('pages.document', dict['title' => 'T'])
                ->render(),
            '<!DOCTYPE html><html><head></head><body>T</body></html>',
        ),
        'An <html> root renders as a document',
    );

    $factory->composer('pages.*', $view ==> $view->with('name', 'Composed'));
    invariant(
        await $factory->make('pages.greeting', dict['name' => 'Ada'])
            ->render() ===
            '<p>Hello <strong>Composed</strong></p>',
        'Composers run before rendering and may change the data',
    );

    $directory = \sys_get_temp_dir().'/views-'.\bin2hex(\random_bytes(6));
    \mkdir($directory.'/partials', 0777, true);
    \file_put_contents($directory.'/partials/banner.html', '<b>static</b>');
    try {
        $factory->addLocation($directory);
        invariant(
            await $factory->make('partials.banner')->render() ===
                '<b>static</b>',
            'Unregistered names fall back to static files in the view paths',
        );
    } finally {
        \unlink($directory.'/partials/banner.html');
        \rmdir($directory.'/partials');
        \rmdir($directory);
    }

    $concrete = $factory;
    $concrete->startComponent(
        $data ==>
            <p>{($data['slot'] ?? null) as \Illuminate\View\ComponentSlot}</p>,
    );
    echo 'slot <text>';
    invariant(
        await $concrete->renderComponent() === '<p>slot &lt;text&gt;</p>',
        'XHP components receive their default slot',
    );

    $mailable = (new Mailable())->view(
        async $data ==> await $factory->make('emails.welcome', $data)->render(),
        dict['name' => 'Grace'],
    );
    invariant(
        await $mailable->render() === 'Welcome, Grace!',
        'A mail view can render a named view through the factory',
    );

    $session = new Store('session', new ArraySessionHandler(120));
    $errors = (new ViewErrorBag())
        ->put('default', new MessageBag(dict['name' => 'Required']));
    $session->put('errors', $errors);
    $request = new Request('GET', '/');
    $request->setLaravelSession($session);
    await (new ShareErrorsFromSession($factory))->handle(
        $request,
        async $_ ==> new Response('ok', 200),
    );
    invariant(
        $concrete->shared('errors') === $errors,
        'The middleware shares the session errors with views',
    );
    $request->setLaravelSession(
        new Store('session', new ArraySessionHandler(120)),
    );
    await (new ShareErrorsFromSession($factory))->handle(
        $request,
        async $_ ==> new Response('ok', 200),
    );
    invariant(
        $concrete->shared('errors') is ViewErrorBag &&
            $concrete->shared('errors') !== $errors,
        'An empty error bag is shared when the session has none',
    );

    // view() renders an XHP tree, or a named view with its data, straight
    // into a response that a route can return. The response factory takes
    // the current request, which the application binds while handling one.
    $app->instance<Request>(new Request('GET', '/'));
    $response = await \view(<p>Hi <strong>{'<Samantha>'}</strong></p>);
    invariant(
        $response->getStatusCode() === 200 &&
            $response->getContent() ===
                '<p>Hi <strong>&lt;Samantha&gt;</strong></p>',
        'view() renders an XHP tree into a response',
    );
    $response =
        await \view(<p>Gone</p>, dict[], 410, dict['X-Reason' => 'removed']);
    invariant(
        $response->getStatusCode() === 410 &&
            ($response->headers['X-Reason'] ?? null) === 'removed',
        'view() takes a status and headers for an XHP tree',
    );
    $response = await \view('emails.welcome', dict['name' => 'Samantha']);
    invariant(
        $response->getContent() === 'Welcome, Samantha!',
        'view() renders a named view with its data, as Laravel\'s view() does',
    );
    $response =
        await \view(vec['missing', 'emails.welcome'], dict['name' => 'Ada']);
    invariant(
        $response->getContent() === 'Welcome, Ada!',
        'view() renders the first named view that exists',
    );
    $thrown = false;
    try {
        await \view(<p />, dict['name' => 'Ada']);
    } catch (\InvalidArgumentException $_) {
        $thrown = true;
    }
    invariant($thrown, 'An XHP tree takes its data as attributes');

    echo "views ok\n";
}
