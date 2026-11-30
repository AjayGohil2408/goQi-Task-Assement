FROM php:8.2-apache
RUN apt-get update && apt-get install -y --no-install-recommends libonig-dev && docker-php-ext-install pdo_mysql mbstring && rm -rf /var/lib/apt/lists/* && a2enmod rewrite headers
COPY public/ /var/www/html/
RUN printf '<Directory /var/www/html>\nAllowOverride All\n</Directory>\nDirectoryIndex index.php\n' > /etc/apache2/conf-available/task-manager.conf && a2enconf task-manager
EXPOSE 80
