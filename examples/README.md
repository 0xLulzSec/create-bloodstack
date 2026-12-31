# Examples

Generate each template into a scratch directory and run the result:

```bash
blood run -- demo-minimal --dir /tmp/demo
blood run -- demo-api --template api --dir /tmp/demo
blood run -- demo-full --template full --dir /tmp/demo

cd /tmp/demo/demo-full
blood test
blood run
```

Preview a plan without writing anything:

```bash
blood run -- demo-full --template full --dry-run
```
