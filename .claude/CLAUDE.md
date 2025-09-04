# Claude Code Instructions for solid-notify

## **Critical Requirements**
- **ALL COMMANDS MUST USE DOCKER** - No direct local Ruby/Rails/bundler commands
- **LOAD RAILS 8 CONTEXT** from Context7 MCP before each implementation phase
- **UPDATE CHANGELOG** immediately after each step in `.claude/changelog.md`

## **Docker Environment Setup**
```bash
# Ruby gem development
docker run --rm -v $(pwd):/workspace -w /workspace ruby:3.3 [command]

# Rails testing/development 
docker run --rm -v $(pwd):/workspace -w /workspace ruby:3.3-alpine [command]
```

## **Context Loading Protocol**
Before each phase:
1. Use Context7 MCP to load Rails 8.0 documentation
2. Focus on relevant APIs (Active Job, Rails Engine, etc.)
3. Update implementation based on latest Rails 8 patterns
4. Document any API changes in changelog

## **File Structure Tracking**
Maintain exact file structure in implementation plan and update as files are created.

## **Changelog Requirements**
Update `.claude/changelog.md` after:
- Each Docker command execution
- File creation/modification
- Phase completion
- Design decision changes
- Context loading discoveries

## **Testing Strategy**
All testing must be done via Docker containers with proper Rails 8 setup.

## **Implementation Phases**
Follow the detailed phases in `implementation-plan.md` with:
- Docker requirement overlays
- **TDD approach** - Write tests first, then implementation
- Context7 MCP Rails 8 context loading before each phase

## **TDD Workflow**
1. Load relevant Rails 8 context from MCP
2. Write failing test first
3. Implement minimal code to make test pass  
4. Refactor while keeping tests green
5. Update changelog with progress
6. Repeat for next feature

## **Test Structure**
```
spec/
├── spec_helper.rb
├── rails_helper.rb
├── solid_notify/
│   ├── configuration_spec.rb
│   ├── notification_spec.rb
│   ├── delivery_job_spec.rb
│   └── adapters/
│       ├── email_adapter_spec.rb
│       ├── sms_adapter_spec.rb
│       ├── telegram_adapter_spec.rb
│       └── whatsapp_adapter_spec.rb
├── generators/
│   └── install_generator_spec.rb
└── integration/
    └── solid_notify_spec.rb
```