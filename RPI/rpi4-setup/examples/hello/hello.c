// SPDX-License-Identifier: GPL-2.0
#include <linux/module.h>
#include <linux/platform_device.h>
#include <linux/of.h>

static int hello_probe(struct platform_device *pdev)
{
	const char *msg = "(none)";
	u32 count = 1;

	of_property_read_string(pdev->dev.of_node, "message", &msg);
	of_property_read_u32(pdev->dev.of_node, "count", &count);
	while (count--)
		dev_info(&pdev->dev, "hello from DT: %s\n", msg);
	return 0;
}

static void hello_remove(struct platform_device *pdev)
{
	dev_info(&pdev->dev, "goodbye\n");
}

static const struct of_device_id hello_of_match[] = {
	{ .compatible = "tur461,hello" },
	{ }
};
MODULE_DEVICE_TABLE(of, hello_of_match);

static struct platform_driver hello_driver = {
	.probe = hello_probe,
	.remove = hello_remove,
	.driver = { .name = "tur461-hello", .of_match_table = hello_of_match },
};
module_platform_driver(hello_driver);

MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("RPi4 hello platform driver");
