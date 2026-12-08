namespace Illuminate\View;

use namespace HH\Lib\Dict;
use type Illuminate\View\Concerns\ComponentView;

// Laravel's AnonymousComponent: a component that is only a view and its
// data.
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class AnonymousComponent extends Component {
    // Create a new anonymous component instance.
    public function __construct(
        protected string $view,
        protected dict<string, mixed> $data,
    ) {}

    // Get the view / view contents that represent the component.
    <<__Override>>
    public function render(): ComponentView {
        return $this->view;
    }

    // Get the data that should be supplied to the view.
    <<__Override>>
    public function data(): dict<string, mixed> {
        $attributes = $this->attributes ?? $this->newAttributeBag();
        $this->attributes = $attributes;

        $parent = $this->data['attributes'] ?? null;

        return Dict\merge(
            $parent is ComponentAttributeBag
                ? $parent->getAttributes()
                : dict[],
            $attributes->getAttributes(),
            $this->data,
            dict['attributes' => $attributes],
        );
    }
}
