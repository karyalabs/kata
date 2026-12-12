# Design research · December 2026

The question for the first prototype was where interaction rules should live.
These references informed the design. The code in this repository is an
independent Dart and Flutter experiment.

| Reference | Useful observation | Decision to test in Kata |
| --- | --- | --- |
| [Vercel UI SDK](https://ui-sdk.dev/) and [agent bridge](https://ui-sdk.dev/docs/agents/connect-an-agent) | Behaviors can be combined into primitives. An agent can inspect components and request actions. | Start with a capability for one collection. Keep component discovery and transport outside the core. |
| [Vercel permission model](https://ui-sdk.dev/docs/agents/connect-an-agent/permissions) | Visibility and permission to act are separate concerns. | Project explicit read and write sets. Recheck every write even if the UI previously advertised the action. |
| [React Aria selection](https://react-aria.adobe.com/selection) | Collection keys express membership independently of rendered elements. | Repeated labels are legal. Selection refers to IDs. Defer unbounded “select all” semantics. |
| [Zag](https://zagjs.com/overview/introduction) and [Ark UI](https://ark-ui.com/docs/components/listbox) | State machines and collection-aware parts give interaction logic a home outside markup. | Try explicit transitions for one control before committing to a general statechart abstraction. |
| [Radix composition](https://www.radix-ui.com/primitives/docs/guides/composition) and [Headless UI listbox](https://headlessui.com/react/listbox) | Consumers supply markup and styling while the library owns interaction wiring. | A Flutter builder returns the visible row. The binding owns gesture, focus and semantic wrappers so users cannot accidentally omit them. |
| [Headless for Flutter](https://pub.dev/packages/headless) | Existing Flutter work covers behavior-oriented components, shared interaction infrastructure and visual presets. | Test whether a pure Dart controller, observable decisions and explicitly scoped agent access add value to a custom Flutter UI. |
| [Flutter shortcuts](https://docs.flutter.dev/ui/interactivity/actions-and-shortcuts) and [DevTools extensions](https://docs.flutter.dev/tools/devtools/extensions) | Flutter provides input dispatch and a place for package-specific developer tools. | Use Flutter's focus system today. Prototype the inspector in the app before committing to a service protocol. |
| [WAI-ARIA listbox pattern](https://www.w3.org/WAI/ARIA/apg/patterns/listbox/) | Focus and selection are distinct, especially with multiple selection. | Test movement without selection, Shift ranges, and one semantic activation per input. Adapt to native platform conventions. |

## What would change our minds?

If a second control cannot reuse the controller without taking ownership of
focus, split navigation out. If a coding agent has to recreate selection
rules to implement a new visual design, the builder contract is too narrow.
If raw interaction events are required to drive an agent, the capability
boundary is too broad. These are testable design questions for the next RFC.
