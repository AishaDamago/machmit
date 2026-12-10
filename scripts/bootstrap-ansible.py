#!/usr/bin/env python3
"""Minimaler Bootstrap: Nur Ansible wird hier installiert.

Alle weiteren Pakete und Einstellungen verwaltet danach Ansible (ansible/prepare-host.yml).
"""

from kurslib import fail, run

if run("sudo", "-n", "true", check=False, capture=True).returncode != 0:
    fail("Der Runner-Benutzer braucht sudo ohne Passwort. Siehe docs/VM_EINRICHTUNG.md.")

APT_ENV = {"DEBIAN_FRONTEND": "noninteractive"}
run("sudo", "apt-get", "update", extra_env=APT_ENV)
run("sudo", "apt-get", "install", "-y", "ansible", "python3", "python3-apt", extra_env=APT_ENV)
run("ansible-playbook", "--version")
