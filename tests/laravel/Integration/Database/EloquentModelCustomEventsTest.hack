namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use namespace Hacklar;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Eloquent\Attributes\ObservedBy;
use type Illuminate\Events\Dispatcher;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentModelCustomEventsTest.php.
 *
 * The test_model1 and eloquent_model_stub_with_custom_event_from_traits
 * tables become the fixtures DbtEventModel and DbtCustomEvent over an
 * in-memory SQLite database.
 *
 * Hack-forced differences:
 * - $dispatchesEvents = ['created' => CustomEvent::class] becomes
 *   customModelEvents(), mapping created to a typed dispatcher of
 *   CustomEvent; Event::listen(CustomEvent::class, ...) listens on that
 *   dispatcher, and $_SERVER['fired_event'] is a static.
 * - Laravel calls initializeCustomEventTrait() by name; the model calls it
 *   from initializeTraits(), as the port initializes traits explicitly.
 * - The observer is a ModelObserverProvider registration naming
 *   customEvent, as observers are typed listener tables here, and
 *   completeCustomAction() is async because model events are.
 * - The boolean columns are ?int fields, so true is checked as 1. The
 *   model starts with both attributes null, since a typed column read of an
 *   attribute the model never set is an error rather than null.
 */
final class EloquentModelCustomEventsTest extends TestCase {
    private static bool $firedEvent = false;

    <<__Override>>
    protected function setUp(): void {
        $created = new Dispatcher<CustomEvent>();
        DbtCustomEventModel::$created = $created;
        $created->listen(async $_ ==> {
            self::$firedEvent = true;
        });
    }

    public async function testFlushListenersClearsCustomEvents(
    ): Awaitable<void> {
        $db = await integration_database();
        self::$firedEvent = false;

        DbtCustomEventModel::flushEventListeners();

        await DbtCustomEventModel::create($db, shape());

        self::assertFalse(self::$firedEvent);
    }

    public async function testCustomEventListenersAreFired(): Awaitable<void> {
        $db = await integration_database();
        self::$firedEvent = false;

        await DbtCustomEventModel::create($db, shape());

        self::assertTrue(self::$firedEvent);
    }

    public async function testAddObservableEventFromTrait(): Awaitable<void> {
        $model = new EloquentModelStubWithCustomEventFromTrait(
            await integration_database(),
            shape('custom_attribute' => null, 'observer_attribute' => null),
        );

        self::assertNull($model->getAttribute(#custom_attribute));
        self::assertNull($model->getAttribute(#observer_attribute));

        await $model->completeCustomAction();

        self::assertSame(1, $model->getAttribute(#custom_attribute));
        self::assertSame(1, $model->getAttribute(#observer_attribute));
    }
}

final class CustomEvent {}

final class DbtCustomEventModel extends Models\DbtEventModel {
    public static ?Dispatcher<CustomEvent> $created = null;

    <<__Override>>
    protected static function customModelEvents(
    ): dict<string, Hacklar\ModelEventDispatch<Models\DbtEventModel>> {
        $created = self::$created;
        if ($created is null) return dict[];
        return dict[
            'created' => Hacklar\ModelEventDispatch::using<
                Models\DbtEventModel,
                CustomEvent,
            >($created, $_ ==> new CustomEvent()),
        ];
    }
}

trait CustomEventTrait {
    require extends Models\DbtCustomEvent;

    public async function completeCustomAction(): Awaitable<void> {
        $this->setAttribute(#custom_attribute, 1);
        await $this->fireModelEvent('customEvent');
    }

    public function initializeCustomEventTrait(): void {
        $this->addObservableEvents(vec['customEvent']);
    }
}

/* HAKANA_IGNORE[UnusedClass] Registered through ObservedBy. */
final class CustomObserver implements Hacklar\ModelObserverProvider {
    public static function registration(): Hacklar\ModelObserverRegistration {
        return Hacklar\ModelObserverRegistration::forModel<
            EloquentModelStubWithCustomEventFromTrait,
        >(dict[
            'customEvent' => (
                EloquentModelStubWithCustomEventFromTrait $model,
            ) ==> {
                $model->setAttribute(#observer_attribute, 1);
                return null;
            },
        ]);
    }
}

<<ObservedBy(CustomObserver::class)>>
final class EloquentModelStubWithCustomEventFromTrait
    extends Models\DbtCustomEvent {
    use CustomEventTrait;

    <<__Override>>
    protected function initializeTraits(): void {
        parent::initializeTraits();
        $this->initializeCustomEventTrait();
    }
}

<<__EntryPoint>>
async function laravel_integration_eloquent_model_custom_events_test(
): Awaitable<void> {
    await (new EloquentModelCustomEventsTest())->run();
}
