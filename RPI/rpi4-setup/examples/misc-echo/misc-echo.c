// SPDX-License-Identifier: GPL-2.0
/*
 * misc-echo: a character device /dev/echo0. Whatever you write can be read back.
 * Shows file_operations, copy_to/from_user safety, locking, a module parameter and sysfs-visible state.
 *   echo hi > /dev/echo0; cat /dev/echo0
 */
#include <linux/module.h>
#include <linux/miscdevice.h>
#include <linux/fs.h>
#include <linux/mutex.h>
#include <linux/uaccess.h>

static char buf[256];
static size_t buf_len;
static DEFINE_MUTEX(buf_lock);

static unsigned int upper;
module_param(upper, uint, 0644);
MODULE_PARM_DESC(upper, "1 = convert written text to upper case (changeable at runtime in /sys/module/misc_echo/parameters)");

static ssize_t echo_read(struct file *f, char __user *ubuf, size_t count, loff_t *ppos)
{
	ssize_t ret;

	mutex_lock(&buf_lock);
	ret = simple_read_from_buffer(ubuf, count, ppos, buf, buf_len);
	mutex_unlock(&buf_lock);
	return ret;
}

static ssize_t echo_write(struct file *f, const char __user *ubuf, size_t count, loff_t *ppos)
{
	size_t n = min(count, sizeof(buf) - 1);
	size_t i;

	mutex_lock(&buf_lock);
	if (copy_from_user(buf, ubuf, n)) {
		mutex_unlock(&buf_lock);
		return -EFAULT;
	}
	if (upper)
		for (i = 0; i < n; i++)
			if (buf[i] >= 'a' && buf[i] <= 'z')
				buf[i] -= 'a' - 'A';
	buf_len = n;
	mutex_unlock(&buf_lock);
	pr_debug("misc_echo: stored %zu bytes\n", n);
	return count;
}

static const struct file_operations echo_fops = {
	.owner = THIS_MODULE,
	.read = echo_read,
	.write = echo_write,
	.llseek = default_llseek,
};

static struct miscdevice echo_dev = {
	.minor = MISC_DYNAMIC_MINOR,
	.name = "echo0",
	.fops = &echo_fops,
	.mode = 0666,
};

module_misc_device(echo_dev);

MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("misc char device example");
