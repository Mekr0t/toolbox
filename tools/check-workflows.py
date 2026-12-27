"""Parses the workflows and rejects ${{ }} inside run: blocks.

Exit 0 = fine, 1 = a problem, 3 = PyYAML is not installed.
"""
import pathlib
import sys

try:
    import yaml
except ImportError:
    sys.exit(3)

problems = []
for path in sorted(pathlib.Path(sys.argv[1]).glob('*.yml')):
    workflow = yaml.safe_load(path.read_text(encoding='utf-8'))
    if workflow.get('permissions') != {'contents': 'read'}:
        problems.append(f'{path.name}: top-level permissions must be contents: read')
    for name, job in workflow['jobs'].items():
        if 'uses' in job:
            continue
        if 'timeout-minutes' not in job:
            problems.append(f'{path.name}: job {name} has no timeout')
        for step in job['steps']:
            if '${{' in step.get('run', ''):
                problems.append(f'{path.name}: job {name} expands an expression inside run')
            if step.get('uses', '').startswith('actions/checkout@'):
                if step.get('with', {}).get('persist-credentials') is not False:
                    problems.append(f'{path.name}: job {name} keeps checkout credentials')
print('\n'.join(problems))
sys.exit(1 if problems else 0)
